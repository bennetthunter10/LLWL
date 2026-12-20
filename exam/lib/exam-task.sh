# shellcheck shell=bash
#
# The hands-on task runtime. exam.sh sources this file and calls three things:
#
#     task_session_start     before the first task: make the session manifest
#     task_run QFILE         one task: set it up, wait for Enter, check it
#     task_session_end       on every way out: tear every started task down
#
# A task is a directory next to its question, <id>.d/, holding setup.sh,
# check.sh, solve.sh and teardown.sh (see task-common.sh for what they source).
# setup.sh and teardown.sh run as root through $RUN_PRIV; check.sh runs as the
# person taking the exam, never as root, so it tests what THEY can do.
#
# It needs exam-common.sh (q_field, task_dir) loaded first, as exam.sh does.
#
# task_run returns 0 if check.sh passed, 1 if it failed and 3 if the task could
# not run (the runner records "skipped"): setup failed, no Enter arrived,
# a script is missing, or we are root.
#
# Environment (tests and the runner use these):
#   RUN_PRIV         prefix for privileged commands, default "sudo"; empty for none
#   EXAM_STATE_DIR   where task state lives, default /var/lib/llwl-exam
#   EXAM_TASK_QUIET  1 shows nothing from check.sh (closed-book mode)
#   EXAM_FAKE_ROOT   1 pretends to be root, as in exam.sh

EXAM_TASK_LIB_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=task-common.sh
source "$EXAM_TASK_LIB_DIR/task-common.sh"

: "${RUN_PRIV=sudo}"

# What this session has started, oldest first (parallel lists), and whether a
# session is open.
TASK_STARTED_DIRS=()
TASK_STARTED_IDS=()
TASK_SESSION_ON=0

# _task_priv COMMAND... -- run a command through $RUN_PRIV (a command and its
# arguments, split on spaces), or by itself when RUN_PRIV is empty.
_task_priv() {
	local -a prefix=()
	if [[ -n ${RUN_PRIV:-} ]]; then read -r -a prefix <<<"$RUN_PRIV"; fi
	${prefix[@]+"${prefix[@]}"} "$@"
}

# _task_as_root SCRIPT ID [buffered] -- run one of a task's root scripts with the
# session environment, with stdin closed so it cannot swallow the answers waiting
# for the runner. Closed-book mode hides the script's stdout; its errors always
# show.
#
# With "buffered" the script's output goes to two temporary files and is shown
# only once it has finished, with write errors ignored. Teardown runs this way:
# it runs as root and may be the only thing between the machine and a leftover
# account or unit, and a reader that has gone (the runner piped into head, a
# closed terminal) would otherwise kill it with SIGPIPE, half way, on its next
# line of output. If the files cannot be made it runs unbuffered instead.
_task_as_root() {
	local -a cmd=(env "EXAM_MANIFEST=${EXAM_MANIFEST:-}" "EXAM_TASK_ID=$2" "EXAM_STATE_DIR=$EXAM_STATE_DIR" bash "$1")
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

# task_session_start -- create the state directory and an empty session
# manifest in it (root-owned, mode 600), and export its path as EXAM_MANIFEST.
task_session_start() {
	local manifest
	if ! task_state_dir_ok; then
		warn "EXAM_STATE_DIR must be an absolute path other than /, not '$EXAM_STATE_DIR'"
		return 1
	fi
	manifest=$EXAM_STATE_DIR/session-$$.manifest
	# A session manifest that is already there (same pid, an earlier run) is only
	# reused if it is ours to trust. Checked as the user that will write it.
	if ! _task_priv bash -c 'source "$1"; [[ ! -e $2 && ! -L $2 ]] || task_manifest_trusted "$2"' \
		_ "$EXAM_TASK_LIB_DIR/task-common.sh" "$manifest"; then
		warn "not using the existing $manifest: it is not trusted (a symlink, someone else's, or writable by others)."
		return 1
	fi
	if ! _task_priv mkdir -p -- "$EXAM_STATE_DIR" ||
		! _task_priv bash -c 'umask 077; : >>"$1"' _ "$manifest" ||
		! _task_priv chmod 600 "$manifest"; then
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
	if [[ $EUID -eq 0 || ${EXAM_FAKE_ROOT:-0} == 1 ]]; then
		warn "refusing to run a task as root: its check has to test what you can do."
		return 3
	fi
	if ((!TASK_SESSION_ON)); then
		warn "no task session is open, skipping this task."
		return 3
	fi
	id=$(q_field "$qfile" id)
	dir=$(task_dir "$qfile")
	case $id in
	'' | *[![:alnum:]._-]*)
		info "this task has no usable id, skipping it."
		return 3
		;;
	esac
	for script in setup.sh check.sh teardown.sh; do
		if [[ ! -r $dir/$script ]]; then
			info "this task is missing $script, skipping it."
			return 3
		fi
	done
	export EXAM_TASK_ID=$id EXAM_STATE_DIR
	# On the list before setup runs: a setup that dies halfway still needs its
	# teardown.
	TASK_STARTED_DIRS[${#TASK_STARTED_DIRS[@]}]=$dir
	TASK_STARTED_IDS[${#TASK_STARTED_IDS[@]}]=$id
	if ! _task_as_root "$dir/setup.sh" "$id"; then
		info "setting up this task failed, skipping it."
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

# task_session_end -- tear down every task that was started, newest first, then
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
