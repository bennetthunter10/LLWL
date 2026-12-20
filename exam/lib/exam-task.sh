# shellcheck shell=bash
#
# The hands-on task runtime. exam.sh sources this file and calls these:
#
#     task_session_start     before the first task: clean up after any exam that
#                            never finished, then make the session manifest
#     task_run QFILE         one task: set it up, wait for Enter, check it
#     task_finish            after its verdict: tear that task down
#     task_session_end       on every way out: tear down every task still set up
#     task_recover_stale     what exam.sh cleanup runs: the clean-up step alone
#
# A task is a directory next to its question, <id>.d/, holding setup.sh,
# check.sh, solve.sh and teardown.sh (see task-common.sh for what they source).
# setup.sh and teardown.sh run as root through $RUN_PRIV; check.sh runs as the
# person taking the exam, never as root, so it tests what THEY can do.
#
# It needs exam-common.sh (q_field, task_dir) loaded first, as exam.sh does.
#
# task_run returns 0 if check.sh passed, 1 if it failed and 3 if the task could
# not run (the runner records "skipped" and says so): setup failed, no Enter
# arrived, a script is missing, or we are root.
#
# Environment (tests and the runner use these):
#   RUN_PRIV         prefix for privileged commands, default "sudo"; empty for none
#   EXAM_STATE_DIR   where task state lives, default /var/lib/llwl-exam
#   EXAM_TASK_QUIET  1 shows nothing from check.sh (closed-book mode)
#   EXAM_FAKE_ROOT   1 pretends to be root, as in exam.sh
#   EXAM_BANK        the question bank, to find a leftover task's teardown.sh

EXAM_TASK_LIB_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=task-common.sh
source "$EXAM_TASK_LIB_DIR/task-common.sh"

: "${RUN_PRIV=sudo}"

# What this session has started and not yet torn down, oldest first (parallel
# lists), the index in them of the task task_run set up last ("" when none),
# and whether a session is open.
TASK_STARTED_DIRS=()
TASK_STARTED_IDS=()
TASK_CURRENT=""
TASK_SESSION_ON=0

# _task_priv COMMAND... -- run a command through $RUN_PRIV (a command and its
# arguments, split on spaces), or by itself when RUN_PRIV is empty.
_task_priv() {
	local -a prefix=()
	if [[ -n ${RUN_PRIV:-} ]]; then read -r -a prefix <<<"$RUN_PRIV"; fi
	${prefix[@]+"${prefix[@]}"} "$@"
}

# _task_as_root SCRIPT ID [buffered] [MANIFEST] -- run one of a task's root
# scripts with the session environment, with stdin closed so it cannot swallow the
# answers waiting for the runner. Closed-book mode hides the script's stdout; its
# errors always show. MANIFEST, if given, replaces $EXAM_MANIFEST (cleaning up
# after an earlier session uses that session's manifest).
#
# With "buffered" the script's output goes to two temporary files and is shown
# only once it has finished, with write errors ignored. Teardown runs this way:
# it runs as root and may be the only thing between the machine and a leftover
# account or unit, and a reader that has gone (the runner piped into head, a
# closed terminal) would otherwise kill it with SIGPIPE, half way, on its next
# line of output. If the files cannot be made it runs unbuffered instead.
_task_as_root() {
	local -a cmd=(env "EXAM_MANIFEST=${4-${EXAM_MANIFEST:-}}" "EXAM_TASK_ID=$2" "EXAM_STATE_DIR=$EXAM_STATE_DIR" bash "$1")
	local out="" err="" rc=0
	if [[ ${3-} == buffered ]]; then
		out=$(mktemp "${TMPDIR:-/tmp}/llwl-exam-out.XXXXXX" 2>/dev/null) || out=""
		err=$(mktemp "${TMPDIR:-/tmp}/llwl-exam-err.XXXXXX" 2>/dev/null) || err=""
		if [[ -z $out || -z $err ]]; then
			rm -f -- "$out" "$err"
			out="" err=""
		fi
	fi
	if [[ -n $out ]]; then
		_task_priv "${cmd[@]}" </dev/null >"$out" 2>"$err" || rc=$?
		if [[ ${EXAM_TASK_QUIET:-0} != 1 ]]; then cat -- "$out" 2>/dev/null || true; fi
		cat -- "$err" >&2 2>/dev/null || true
		rm -f -- "$out" "$err"
		return "$rc"
	fi
	if [[ ${EXAM_TASK_QUIET:-0} == 1 ]]; then
		_task_priv "${cmd[@]}" </dev/null >/dev/null
	else
		_task_priv "${cmd[@]}" </dev/null
	fi
}

# _task_stale_manifests -- the session manifests in the state directory that
# are not this shell's, one path per line. Listed as the user (the directory is
# root's but readable by everyone), or as root if it cannot be read.
_task_stale_manifests() {
	local m
	[[ -d $EXAM_STATE_DIR ]] || return 0
	if [[ ! -r $EXAM_STATE_DIR || ! -x $EXAM_STATE_DIR ]]; then
		_task_priv find "$EXAM_STATE_DIR" -maxdepth 1 -name 'session-*.manifest' ! -name "session-$$.manifest" 2>/dev/null || true
		return 0
	fi
	for m in "$EXAM_STATE_DIR"/session-*.manifest; do
		[[ -e $m || -L $m ]] || continue
		[[ $m != "$EXAM_STATE_DIR/session-$$.manifest" ]] || continue
		printf '%s\n' "$m"
	done
}

# _task_bank_teardown ID -- print the teardown.sh of the task called ID in
# $EXAM_BANK, or fail if the bank has no such task.
_task_bank_teardown() {
	local q
	while IFS= read -r q; do
		[[ -n $q && $(q_id "$q") == "$1" ]] || continue
		[[ $(q_field "$q" type) == task && -r $(task_dir "$q")/teardown.sh ]] || return 1
		printf '%s\n' "$(task_dir "$q")/teardown.sh"
		return 0
	done <<<"$(bank_questions "${EXAM_BANK:-$EXAM_TASK_LIB_DIR/../bank}" 2>/dev/null || true)"
	return 1
}

# task_recover_stale -- tear down what an exam that never finished left set up
# (kill -9, a crash, power lost, a terminal closed while teardown waited for a
# password). For each session-<pid>.manifest whose process is gone: check, as
# root, that the manifest can be trusted, then run the teardown of each task it
# names, newest first, against that manifest. A manifest that cannot be trusted,
# names a task the bank does not have, or whose teardown fails is kept, with a
# warning that says what to do. A session whose process still runs (another
# exam) is left alone. Sets TASK_STALE_FOUND to the number of dead sessions
# found. Returns 0 when nothing is left over, 1 when something is.
TASK_STALE_FOUND=0
task_recover_stale() {
	local m pid ids names id td rc=0 one
	local -a list=()
	TASK_STALE_FOUND=0
	task_state_dir_ok || return 0
	while IFS= read -r m; do
		[[ -n $m ]] && list[${#list[@]}]=$m
	done <<<"$(_task_stale_manifests)"
	for m in ${list[@]+"${list[@]}"}; do
		pid=${m##*/session-}
		pid=${pid%.manifest}
		[[ $pid =~ ^[0-9]+$ ]] || continue
		# ps, not kill -0: kill -0 on a root process fails for a normal user.
		if ps -p "$pid" >/dev/null 2>&1; then
			info "session $pid is still running (another exam?), so its manifest $m is left alone."
			continue
		fi
		TASK_STALE_FOUND=$((TASK_STALE_FOUND + 1))
		# The ids, distinct, newest first, read as root from a trusted manifest.
		if ! ids=$(_task_priv bash -c 'source "$1"
if ! task_manifest_trusted "$2"; then
	printf "%s\n" "$_TASK_WHY" >&2
	exit 1
fi
awk "!seen[\$1]++ { id[++n] = \$1 } END { for (i = n; i > 0; i--) print id[i] }" "$2"' \
			_ "$EXAM_TASK_LIB_DIR/task-common.sh" "$m"); then
			warn "not cleaning up after session $pid: its manifest $m is not trusted (see above)."
			_task_stale_help "$m"
			rc=1
			continue
		fi
		names=$(printf '%s' "$ids" | tr '\n' ' ')
		[[ -z $ids ]] ||
			info "An exam that did not finish (session $pid) left $names set up; cleaning that up first."
		one=0
		while IFS= read -r id; do
			[[ -n $id ]] || continue
			if ! [[ $id =~ ^[A-Za-z0-9_-]+$ ]] || ! td=$(_task_bank_teardown "$id"); then
				warn "session $pid left '$id' set up, which is not a task in this exam's bank."
				one=1
				continue
			fi
			if ! _task_as_root "$td" "$id" buffered "$m"; then
				warn "tearing down $id did not finish cleanly; see above."
				one=1
			fi
		done <<<"$ids"
		_task_priv env "EXAM_MANIFEST=$m" "EXAM_STATE_DIR=$EXAM_STATE_DIR" \
			bash -c 'source "$1"; task_state_cleanup' _ "$EXAM_TASK_LIB_DIR/task-common.sh" || one=1
		if ((one)) || _task_priv test -e "$m"; then
			warn "session $pid is not fully cleaned up."
			_task_stale_help "$m"
			rc=1
		fi
	done
	return "$rc"
}

# _task_stale_help MANIFEST -- what to do about a manifest that stays.
_task_stale_help() {
	warn "its manifest stays at $1. Run exam/exam.sh cleanup to try again, or see \"If the machine died mid-exam\" in exam/README.md for doing it by hand."
}

# _task_manifest_make MANIFEST -- make the state directory (readable by all, so
# the runner can see which sessions are there) and MANIFEST in it, as root, mode
# 600, keeping what is already in a manifest that is there.
_task_manifest_make() {
	_task_priv bash -c 'mkdir -p -- "$1" && (umask 077 && : >>"$2") && chmod 600 "$2"' _ "$EXAM_STATE_DIR" "$1"
}

# task_session_start -- clean up after any earlier exam that never finished,
# then create the state directory and an empty session manifest in it
# (root-owned, mode 600), and export its path as EXAM_MANIFEST.
task_session_start() {
	local manifest
	if ! task_state_dir_ok; then
		warn "EXAM_STATE_DIR must be an absolute path whose last part starts with llwl-exam, not '$EXAM_STATE_DIR'"
		return 1
	fi
	task_recover_stale || true
	manifest=$EXAM_STATE_DIR/session-$$.manifest
	# A session manifest that is already there (same pid, an earlier run) is only
	# reused if it is ours to trust. Checked as the user that will write it.
	if ! _task_priv bash -c 'source "$1"; [[ ! -e $2 && ! -L $2 ]] || task_manifest_trusted "$2"' \
		_ "$EXAM_TASK_LIB_DIR/task-common.sh" "$manifest"; then
		warn "not using the existing $manifest: it is not trusted (a symlink, someone else's, or writable by others)."
		return 1
	fi
	if ! _task_manifest_make "$manifest"; then
		warn "could not create the task session in $EXAM_STATE_DIR"
		_task_priv rm -f -- "$manifest" 2>/dev/null || true
		_task_priv rmdir -- "$EXAM_STATE_DIR" 2>/dev/null || true
		return 1
	fi
	EXAM_MANIFEST=$manifest
	export EXAM_MANIFEST EXAM_STATE_DIR
	TASK_SESSION_ON=1
}

# task_run QFILE -- run one hands-on task. The runner has already shown the
# question, so this prints only what is new.
task_run() {
	local qfile=$1 id dir script rc=0 line=""
	TASK_CURRENT=""
	if [[ $EUID -eq 0 || ${EXAM_FAKE_ROOT:-0} == 1 ]]; then
		warn "refusing to run a task as root: its check has to test what you can do."
		return 3
	fi
	if ((!TASK_SESSION_ON)); then
		warn "no task session is open."
		return 3
	fi
	id=$(q_field "$qfile" id)
	dir=$(task_dir "$qfile")
	case $id in
	'' | *[![:alnum:]._-]*)
		info "this task has no usable id."
		return 3
		;;
	esac
	for script in setup.sh check.sh teardown.sh; do
		if [[ ! -r $dir/$script ]]; then
			info "this task is missing $script."
			return 3
		fi
	done
	export EXAM_TASK_ID=$id EXAM_STATE_DIR
	# On the list before setup runs: a setup that dies halfway still needs its
	# teardown.
	TASK_CURRENT=${#TASK_STARTED_DIRS[@]}
	TASK_STARTED_DIRS[${#TASK_STARTED_DIRS[@]}]=$dir
	TASK_STARTED_IDS[${#TASK_STARTED_IDS[@]}]=$id
	if ! _task_as_root "$dir/setup.sh" "$id"; then
		info "setting up this task failed."
		# Most often what is in the way is what an exam that never finished left.
		if [[ -n $(_task_stale_manifests) ]]; then
			info "An earlier exam that did not finish may have left that behind: run exam/exam.sh cleanup, then start the exam again."
		fi
		return 3
	fi
	info "The machine is ready. Work on it, then press Enter to check."
	if ! IFS= read -r line && [[ -z $line ]]; then return 3; fi
	if [[ ${EXAM_TASK_QUIET:-0} == 1 ]]; then
		bash "$dir/check.sh" </dev/null >/dev/null 2>&1 || rc=$?
	else
		bash "$dir/check.sh" </dev/null || rc=$?
	fi
	((rc == 0)) || return 1
}

# task_finish -- tear down the task task_run set up last, now that it has its
# verdict, so what it planted (a broken sudoers rule, a boot-blocking fstab
# line) does not stay for the rest of the exam. On success it leaves the list
# and the session manifest is made again if its teardown removed it (the
# manifest stays until the session ends). On failure, a warning, and the task
# stays on the list for task_session_end to try again. Returns 0 when there was
# nothing to do.
task_finish() {
	local i=$TASK_CURRENT j
	local -a dirs=() ids=()
	TASK_CURRENT=""
	[[ -n $i ]] && ((TASK_SESSION_ON)) || return 0
	if [[ ${EXAM_TASK_QUIET:-0} != 1 ]]; then info "Putting back what this task changed."; fi
	if ! _task_as_root "${TASK_STARTED_DIRS[i]}/teardown.sh" "${TASK_STARTED_IDS[i]}" buffered; then
		warn "tearing down ${TASK_STARTED_IDS[i]} did not finish cleanly; see above. The exam tries again when it ends."
		return 1
	fi
	for ((j = 0; j < ${#TASK_STARTED_DIRS[@]}; j++)); do
		((j != i)) || continue
		dirs[${#dirs[@]}]=${TASK_STARTED_DIRS[j]}
		ids[${#ids[@]}]=${TASK_STARTED_IDS[j]}
	done
	TASK_STARTED_DIRS=(${dirs[@]+"${dirs[@]}"})
	TASK_STARTED_IDS=(${ids[@]+"${ids[@]}"})
	_task_manifest_make "$EXAM_MANIFEST" || true
}

# task_session_end -- tear down every task still set up, newest first, then
# remove the session manifest and the state directory if they are empty. One
# failing teardown is reported and the rest still run. A second call does
# nothing, and so does one when no session was started.
task_session_end() {
	local i rc=0
	((TASK_SESSION_ON)) || return 0
	TASK_SESSION_ON=0
	i=${#TASK_STARTED_DIRS[@]}
	while ((i > 0)); do
		i=$((i - 1))
		if ! _task_as_root "${TASK_STARTED_DIRS[i]}/teardown.sh" "${TASK_STARTED_IDS[i]}" buffered; then
			warn "tearing down ${TASK_STARTED_IDS[i]} did not finish cleanly; see above."
			rc=1
		fi
	done
	TASK_STARTED_DIRS=()
	TASK_STARTED_IDS=()
	# Runs task_state_cleanup as root: the manifest belongs to root.
	_task_priv env "EXAM_MANIFEST=${EXAM_MANIFEST:-}" "EXAM_STATE_DIR=$EXAM_STATE_DIR" \
		bash -c 'source "$1"; task_state_cleanup' _ "$EXAM_TASK_LIB_DIR/task-common.sh" || rc=1
	return "$rc"
}
