# shellcheck shell=bash
#
# Helpers for hands-on exam tasks. Source this file, don't execute it. A task's
# setup.sh and teardown.sh source it and run as root:
#
#     source "$(dirname "$0")/../../lib/task-common.sh"
#
# Everything a task creates is written down in the session manifest, and
# teardown reads that file back. The manifest is a file on disk, so it is
# input, not authority (see exercises/README.md, "Adding a lab"): every line is
# checked against an allow-list before anything is acted on, and anything that
# fails is refused with a warning and left in place. A manifest that says
# "user root" or "path /etc/passwd" gets a refusal, not a deletion.
#
# One manifest serves the whole run, and each line says who owns it:
#
#     <taskid> <kind> <value>
#
# Kinds are path, unit, user, group and note. EXAM_TASK_ID names the owner
# (default "standalone"), and teardown only ever touches its own lines. Record
# things in the order you create them: teardown walks the lines backwards, so a
# unit recorded after its unit file is disabled before the file goes.
#
# Environment (tests move these into a temp directory):
#   EXAM_STATE_DIR  where task state lives, default /var/lib/llwl-exam
#   EXAM_MANIFEST   the manifest file, default $EXAM_STATE_DIR/standalone.manifest
#   EXAM_TASK_ID    who owns the lines this shell writes and tears down
#   EXAM_FINDMNT    the findmnt command to use, default findmnt
#   EXAM_FAKE_EUID  test seam: the effective uid the manifest owner check expects
#   EXAM_SYSTEMD_DIR  where unit files and their boot links live, default /etc/systemd/system
#   EXAM_MOUNTINFO  test seam: the file mountinfo_rows reads, default /proc/self/mountinfo
#
# Like the rest of exam/lib this runs on bash 3.2: no associative arrays, no
# mapfile, no ${v,,}, no readlink -f.

# exam-common.sh has usually loaded the output helpers already. Sourcing them
# again would zero their pass/fail counters, so only do it when they are absent.
if ! command -v warn >/dev/null 2>&1; then
	# shellcheck source=../../exercises/lib/common.sh
	source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../../exercises/lib/common.sh"
fi

EXAM_STATE_DIR=${EXAM_STATE_DIR:-/var/lib/llwl-exam}

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

# _task_clean_abs PATH -- print PATH without trailing slashes, or fail if it is
# not absolute, is "/", has an empty, "." or ".." segment, or holds anything but
# printable ASCII (space to tilde) or a backslash. Every byte from 0x7f up is
# refused because findmnt --raw writes each of them as \xNN, so a mount beneath
# such a path could not be matched against it. LC_ALL=C makes the range a byte
# comparison whatever locale the caller has.
_task_clean_abs() {
	local LC_ALL=C
	local p=${1-} rest seg
	[[ $p == /* ]] || return 1
	case $p in *[!\ -~]* | *\\*) return 1 ;; esac
	while [[ $p == */ ]]; do p=${p%/}; done
	[[ -n $p ]] || return 1
	rest=${p#/}
	while :; do
		seg=${rest%%/*}
		case $seg in '' | . | ..) return 1 ;; esac
		[[ $rest == */* ]] || break
		rest=${rest#*/}
	done
	printf '%s\n' "$p"
}

# task_state_dir_ok -- is EXAM_STATE_DIR something this runtime may create and
# remove? A clean absolute path whose last part starts with llwl-exam: everything
# inside it may be deleted, so a slip such as EXAM_STATE_DIR=/etc must not count.
task_state_dir_ok() {
	local p
	p=$(_task_clean_abs "$EXAM_STATE_DIR") || return 1
	[[ ${p##*/} == llwl-exam* ]]
}

# task_path_allowed PATH -- 0 only for a path a task may create and delete:
# absolute, no "..", "." or empty segment, not the state directory itself, and
# either inside $EXAM_STATE_DIR (when that passes task_state_dir_ok) or named
# llwl-exam-something. A trailing slash is ignored.
task_path_allowed() {
	local p state
	p=$(_task_clean_abs "${1-}") || return 1
	if task_state_dir_ok && state=$(_task_clean_abs "$EXAM_STATE_DIR"); then
		[[ $p != "$state" ]] || return 1
		[[ $p == "$state"/* ]] && return 0
	fi
	[[ ${p##*/} == llwl-exam-* ]]
}

# task_parent_is_real PATH -- does the directory holding PATH resolve to itself,
# so that deleting PATH cannot be steered through a symlinked parent? A parent
# that resolves elsewhere is fine only if it still lands inside the state
# directory. PATH must already have passed task_path_allowed.
task_parent_is_real() {
	local p parent phys state sphys
	p=$(_task_clean_abs "$1") || return 1
	parent=${p%/*}
	[[ -n $parent ]] || parent=/
	phys=$(cd -P -- "$parent" 2>/dev/null && pwd -P) || return 1
	[[ $phys == "$parent" ]] && return 0
	state=$(_task_clean_abs "$EXAM_STATE_DIR") || return 1
	[[ $p == "$state"/* ]] || return 1
	sphys=$(cd -P -- "$state" 2>/dev/null && pwd -P) || return 1
	[[ $phys == "$sphys" || $phys == "$sphys"/* ]]
}

# task_mounted_at_or_below PATH -- 0 if a filesystem is mounted at PATH or
# anywhere under it, 1 if none is, 2 if that cannot be found out (findmnt is
# missing or fails). The caller must treat 2 as "do not delete". The whole mount
# table is read and compared here: findmnt on a directory that is not itself a
# mountpoint prints nothing even when something is mounted beneath it.
task_mounted_at_or_below() {
	local p=$1 cmd=${EXAM_FINDMNT:-findmnt} out t esc
	command -v "$cmd" >/dev/null 2>&1 || return 2
	out=$("$cmd" -rn -o TARGET 2>/dev/null) || return 2
	# findmnt --raw writes a space in a mount point as \x20, and every byte from
	# 0x7f up as \xNN too. Only the space is translated here, which is enough
	# because _task_clean_abs lets nothing but printable ASCII reach this point:
	# allow wider paths there and this comparison must learn the other escapes.
	esc=${p// /\\x20}
	while IFS= read -r t; do
		if [[ $t == "$esc" || $t == "$esc"/* ]]; then return 0; fi
	done <<<"$out"
	return 1
}

# ---------------------------------------------------------------------------
# The manifest
# ---------------------------------------------------------------------------

# task_manifest_trusted FILE -- is FILE a manifest we may believe? It must not be
# a symlink, must be owned by whoever is running (root, in real use: the file is
# root's, mode 600) and must not be writable by group or others. A manifest that
# someone else could have edited is input from them, whatever the allow-lists
# say. EXAM_FAKE_EUID stands in for the effective uid so the suite can pretend to
# be root; it is read here and nowhere else, and only when not really root.
task_manifest_trusted() {
	local m=$1 euid=$EUID
	# Never for a real root: root must not be talked into trusting a user's file.
	if ((EUID != 0)); then euid=${EXAM_FAKE_EUID:-$EUID}; fi
	if [[ -L $m ]]; then
		_TASK_WHY="$m is a symlink"
		return 1
	fi
	if [[ -z $(find "$m" -maxdepth 0 -uid "$euid" 2>/dev/null) ]]; then
		_TASK_WHY="$m is not owned by the user running this (uid $euid)"
		return 1
	fi
	if [[ -n $(find "$m" -maxdepth 0 \( -perm -020 -o -perm -002 \) 2>/dev/null) ]]; then
		_TASK_WHY="$m is writable by group or others"
		return 1
	fi
}

task_manifest_file() {
	printf '%s\n' "${EXAM_MANIFEST:-$EXAM_STATE_DIR/standalone.manifest}"
}

# task_manifest_add KIND VALUE -- record one thing this task created, as a line
# "<EXAM_TASK_ID> KIND VALUE". Fails (message on stderr, nothing written) for an
# unknown kind, an empty value, a value with a line break in it, or a task id
# that is not a plain word.
task_manifest_add() {
	local kind=${1-} value=${2-} id=${EXAM_TASK_ID:-standalone} m dir
	case $kind in
	path | unit | user | group | note) ;;
	*)
		warn "task_manifest_add: unknown kind '$kind' (use path, unit, user, group or note)"
		return 1
		;;
	esac
	case $id in
	'' | *[![:alnum:]._-]*)
		warn "task_manifest_add: task id '$id' must be letters, digits, dot, dash or underscore"
		return 1
		;;
	esac
	if [[ -z $value ]]; then
		warn "task_manifest_add: empty value for $kind"
		return 1
	fi
	case $value in
	*$'\n'* | *$'\r'*)
		warn "task_manifest_add: a $kind value cannot contain a line break"
		return 1
		;;
	esac
	m=$(task_manifest_file)
	dir=${m%/*}
	if [[ -e $m || -L $m ]] && ! task_manifest_trusted "$m"; then
		warn "task_manifest_add: not writing to the manifest -- $_TASK_WHY"
		return 1
	fi
	[[ -d $dir ]] || mkdir -p -- "$dir"
	(
		umask 077
		printf '%s %s %s\n' "$id" "$kind" "$value" >>"$m"
	)
}

# task_manifest_has KIND VALUE -- 0 if the manifest holds the exact line
# "<EXAM_TASK_ID> KIND VALUE" for the task running now, 1 if not (or if there is
# no manifest). Whole-line, fixed-string match: a value is never read as a
# pattern, and another task's line, or a line for a longer value, does not count.
# This is how a setup tells what an earlier run of the same task made (and so
# may touch again) from what was already on the machine (and may not).
task_manifest_has() {
	local m
	m=$(task_manifest_file)
	[[ -f $m ]] && grep --quiet --line-regexp --fixed-strings -- "${EXAM_TASK_ID:-standalone} ${1-} ${2-}" "$m"
}

# task_claim KIND VALUE -- record KIND VALUE in the manifest unless this task
# has recorded it already. A setup calls it BEFORE it creates the thing, so an
# interrupted setup is still cleaned up, and a re-plant does not write a second
# line. Fails, like task_manifest_add, when the line cannot be written.
task_claim() {
	task_manifest_has "$@" || task_manifest_add "$@"
}

# task_note_get PREFIX -- print what follows PREFIX in this task's newest note
# line that starts with it ("<EXAM_TASK_ID> note PREFIX..."), and return 0; return
# 1 and print nothing if there is none, if the manifest is not trusted, or if
# PREFIX is empty. PREFIX is literal text, never a pattern. A setup records a
# value it must give back ("note swappiness-original=20") and its teardown reads
# it here; the standard teardown drops note lines, so read it first. The value is
# whatever was written: the caller checks that it is what it expects.
task_note_get() {
	local prefix=${1-} m line want val="" found=1
	m=$(task_manifest_file)
	[[ -n $prefix && -f $m ]] || return 1
	task_manifest_trusted "$m" || return 1
	want="${EXAM_TASK_ID:-standalone} note $prefix"
	while IFS= read -r line || [[ -n $line ]]; do
		if [[ $line == "$want"* ]]; then
			val=${line#"$want"}
			found=0
		fi
	done <"$m"
	((found == 0)) || return 1
	printf '%s\n' "$val"
}

# task_record_get FILE KEY -- print the value of KEY from FILE, a text file of
# "key=value" lines that a setup wrote for its checker (a token, a build id, a
# hash), and return 0; return 1 and print nothing if FILE is not readable, KEY is
# empty or no line starts with "KEY=". The value is everything after the first
# "=" of the first such line. The file is read as text, line by line, and never
# sourced: it is a file on disk. KEY is literal text, never a pattern.
task_record_get() {
	local file=${1-} key=${2-} line
	[[ -n $key && -r $file ]] || return 1
	while IFS= read -r line || [[ -n $line ]]; do
		if [[ $line == "$key="* ]]; then
			printf '%s\n' "${line#*=}"
			return 0
		fi
	done <"$file"
	return 1
}

# task_state_cleanup -- remove the manifest if nothing is left in it, then the
# state directory if that is now empty. rmdir, never rm -rf: a directory with
# anything else in it stays.
task_state_cleanup() {
	local m state
	m=$(task_manifest_file)
	if [[ -f $m && ! -L $m ]] && task_path_allowed "$m" && ! grep -q '[^[:space:]]' "$m"; then
		rm -f -- "$m"
	fi
	if task_state_dir_ok && state=$(_task_clean_abs "$EXAM_STATE_DIR") && [[ -d $state && ! -L $state ]]; then
		rmdir -- "$state" 2>/dev/null || true
	fi
}

# ---------------------------------------------------------------------------
# What a setup may touch
#
# The three checks every setup makes before it creates anything, and the one
# thing every re-plant does, in one place.
# ---------------------------------------------------------------------------

# task_refuse_unowned PATH... -- die for the first PATH that exists (or is a
# symlink, even a dangling one) and is not on this task's manifest as a path:
# it was there before the task, so it is somebody's, and a setup must not adopt
# it.
task_refuse_unowned() {
	local p
	for p in "$@"; do
		if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
			die "$p already exists and this task did not create it. Move it aside, then start the task again."
		fi
	done
}

# task_refuse_nondir PATH... -- die for the first PATH that is a symlink or
# exists as anything but a directory. Absent is fine.
task_refuse_nondir() {
	local p
	for p in "$@"; do
		if [[ -L $p ]] || { [[ -e $p ]] && [[ ! -d $p ]]; }; then
			die "$p is not a plain directory. Move it aside, then start the task again."
		fi
	done
}

# task_replant_unit UNIT [EDIT_PATH...] -- part of a re-plant over a task that has
# run before: stop UNIT, clear its failed state, and remove each EDIT_PATH (a
# drop-in, a mask, a copy under /run: what an earlier fix may have put beside the
# unit) that this task recorded, is allowed, and sits under a real directory.
# What the task did not record is never touched.
task_replant_unit() {
	local unit=$1 p
	shift
	systemctl stop -- "$unit" 2>/dev/null || true
	systemctl reset-failed -- "$unit" 2>/dev/null || true
	for p in "$@"; do
		if task_manifest_has path "$p" && task_path_allowed "$p" && task_parent_is_real "$p"; then
			rm -rf -- "$p"
		fi
	done
}

# mountinfo_rows -- every mount on the machine as "ID POINT FSTYPE SOURCE", one per
# line, oldest first, read from /proc/self/mountinfo (anyone may read it, and it
# does not touch the network, so it cannot hang on a mount whose server has
# gone). Each line of the file is "ID PARENT MAJ:MIN ROOT POINT OPTIONS
# [optional fields] - FSTYPE SOURCE SUPEROPTIONS". The kernel writes a space or
# tab in a name as \040 or \011, so each field is one word.
mountinfo_rows() {
	local file=${EXAM_MOUNTINFO:-/proc/self/mountinfo}
	local line left right id _parent _majmin _root point _opts fstype source _super
	# Said outright: whether a failed redirection ends the function under errexit
	# depends on the bash version, and silence would read as "nothing is mounted".
	[[ -r $file ]] || return 1
	while IFS= read -r line || [[ -n $line ]]; do
		[[ $line == *' - '* ]] || continue
		left=${line%% - *}
		right=${line#* - }
		read -r id _parent _majmin _root point _opts <<<"$left"
		read -r fstype source _super <<<"$right"
		printf '%s %s %s %s\n' "$id" "$point" "$fstype" "$source"
	done <"$file"
	return 0
}

# ---------------------------------------------------------------------------
# Teardown
# ---------------------------------------------------------------------------

# Names a task may create, as patterns on the whole name.
_TASK_UNIT_RE='^llwl-exam-[A-Za-z0-9_.@-]+\.(service|socket|timer|mount|path)$'
_TASK_ACCOUNT_RE='^llwl-exam-[a-z0-9_-]+$'

# The verdict on one entry, set by the _task_drop_* helpers and read by the loop.
_TASK_WHY=""

# _task_gate_path VALUE -- may VALUE be deleted? Sets _TASK_P to the cleaned
# path. 0 if so (or if it does not exist, so there is nothing to delete), 1 with
# _TASK_WHY set if not. One place for the gates every deletion passes: on the
# allow-list, its parent not reached through a symlink, and nothing mounted at or
# below it (a mount would have rm -rf walk another filesystem; if findmnt cannot
# answer, the answer is no). Used for path entries and for an account's home.
_task_gate_path() {
	local mounted=0
	_TASK_P=""
	if ! task_path_allowed "$1"; then
		_TASK_WHY="not under ${EXAM_STATE_DIR%/}/ and not named llwl-exam-*, or not a clean absolute path"
		return 1
	fi
	_TASK_P=$(_task_clean_abs "$1")
	[[ -e $_TASK_P || -L $_TASK_P ]] || return 0
	if ! task_parent_is_real "$_TASK_P"; then
		_TASK_WHY="its parent directory is reached through a symlink"
		return 1
	fi
	task_mounted_at_or_below "$_TASK_P" || mounted=$?
	case $mounted in
	0)
		_TASK_WHY="a filesystem is mounted at or below it"
		return 1
		;;
	2)
		_TASK_WHY="cannot tell whether anything is mounted there (is findmnt installed?)"
		return 1
		;;
	esac
}

# _task_drop_path VALUE -- 0 removed or already gone, 1 refused, 2 tried and failed.
_task_drop_path() {
	_task_gate_path "$1" || return 1
	[[ -e $_TASK_P || -L $_TASK_P ]] || return 0
	info "removing $_TASK_P"
	rm -rf -- "$_TASK_P" || true
	if [[ -e $_TASK_P || -L $_TASK_P ]]; then
		_TASK_WHY="it is still there after rm -rf"
		return 2
	fi
}

# _task_drop_unit VALUE -- 0 done, 1 refused, 2 failed. A unit that no longer
# exists, or is already stopped, is not an error.
_task_drop_unit() {
	local link
	if ! [[ $1 =~ $_TASK_UNIT_RE ]]; then
		_TASK_WHY="not a unit named llwl-exam-*.(service|socket|timer|mount|path)"
		return 1
	fi
	info "disabling $1"
	if ! systemctl disable --now -- "$1" >/dev/null 2>&1; then
		# disable --now cannot stop a unit whose file has gone (a learner removed
		# it and ran daemon-reload while it was running): systemd still has it
		# active, as "not-found", and it holds on to whatever it was doing.
		# Stopping it by name works on that, so try that before giving up.
		systemctl stop -- "$1" >/dev/null 2>&1 || true
		if systemctl is-active --quiet -- "$1" 2>/dev/null; then
			_TASK_WHY="it is still running after systemctl disable --now and systemctl stop"
			return 2
		fi
	fi
	# "systemctl disable" removes the links that start a unit at boot only for a
	# unit whose file it can still find. A learner who deleted an enabled unit's
	# file leaves them behind, and nothing else would ever remove them. They are
	# symlinks named exactly like this unit in a .wants/ or .requires/ directory;
	# this unit is on the task's manifest, so they are the task's. Not only the
	# dangling ones: a masked unit's link points at /dev/null and resolves.
	for link in "${EXAM_SYSTEMD_DIR:-/etc/systemd/system}"/*.wants/"$1" "${EXAM_SYSTEMD_DIR:-/etc/systemd/system}"/*.requires/"$1"; do
		[[ -L $link ]] || continue
		info "removing the leftover link $link"
		rm -f -- "$link"
	done
	# A unit that failed, or was stopped from a vanished file, stays in the unit
	# list as "failed" until it is reset.
	systemctl reset-failed -- "$1" >/dev/null 2>&1 || true
}

# _task_drop_user VALUE -- 0 done, 1 refused, 2 failed. The home directory goes
# too, but only when it is somewhere a task's path is allowed to be, is not a
# symlink and has nothing mounted in it; otherwise the account goes and the
# directory stays.
_task_drop_user() {
	local home keep=1
	if ! [[ $1 =~ $_TASK_ACCOUNT_RE ]]; then
		_TASK_WHY="not an account named llwl-exam-*"
		return 1
	fi
	getent passwd "$1" >/dev/null 2>&1 || return 0
	home=$(getent passwd "$1" | cut -d: -f6)
	# The home goes through the gates a path entry does, on the cleaned path
	# (a trailing slash would hide a symlink or a mount from the tests), and
	# must not be a symlink itself. Anything else keeps it.
	if _task_gate_path "$home" && [[ ! -L $_TASK_P ]]; then keep=0; fi
	info "deleting user $1"
	if ((keep)); then
		if [[ -n $home && $home != /nonexistent ]]; then
			warn "keeping the home directory $home of $1 -- it does not look like a task directory"
		fi
		userdel -- "$1" >/dev/null 2>&1 || true
	else
		userdel --remove -- "$1" >/dev/null 2>&1 || true
	fi
	if getent passwd "$1" >/dev/null 2>&1; then
		_TASK_WHY="the account is still there (does it have running processes?)"
		return 2
	fi
}

# _task_drop_group VALUE -- 0 done, 1 refused, 2 failed.
_task_drop_group() {
	if ! [[ $1 =~ $_TASK_ACCOUNT_RE ]]; then
		_TASK_WHY="not a group named llwl-exam-*"
		return 1
	fi
	getent group "$1" >/dev/null 2>&1 || return 0
	info "deleting group $1"
	groupdel -- "$1" >/dev/null 2>&1 || true
	if getent group "$1" >/dev/null 2>&1; then
		_TASK_WHY="the group is still there (is it some account's primary group?)"
		return 2
	fi
}

# task_teardown_standard -- undo this task's manifest lines, newest first. Only
# lines owned by EXAM_TASK_ID are looked at; every other line is left exactly
# as it is. Anything refused or that failed stays in the manifest, with a
# warning, and the rest carries on. Returns 0 if everything this task owned was
# dealt with, 1 if not. When no lines remain the manifest is removed, and then
# the state directory if it is empty.
task_teardown_standard() {
	local id=${EXAM_TASK_ID:-standalone} m line rest kind value i n=0 rc units=0 tmp
	local refused=0 failed=0
	local lines=() gone=()
	m=$(task_manifest_file)
	if [[ -e $m || -L $m ]] && ! task_manifest_trusted "$m"; then
		warn "$id: refusing to act on the manifest -- $_TASK_WHY. Nothing was removed."
		return 1
	fi
	if [[ -f $m ]]; then
		while IFS= read -r line || [[ -n $line ]]; do
			lines[${#lines[@]}]=$line
		done <"$m"
	fi
	n=${#lines[@]}
	i=$n
	while ((i > 0)); do
		i=$((i - 1))
		line=${lines[i]}
		[[ -n ${line//[[:space:]]/} ]] || continue
		if [[ $line != *' '*' '* ]]; then
			warn "ignoring a manifest line with no owner, kind and value: $line"
			continue
		fi
		[[ ${line%% *} == "$id" ]] || continue
		rest=${line#* }
		kind=${rest%% *}
		value=${rest#* }
		rc=0
		_TASK_WHY=""
		case $kind in
		path) _task_drop_path "$value" || rc=$? ;;
		unit)
			_task_drop_unit "$value" || rc=$?
			if ((rc == 0)); then units=1; fi
			;;
		user) _task_drop_user "$value" || rc=$? ;;
		group) _task_drop_group "$value" || rc=$? ;;
		note) ;;
		*)
			_TASK_WHY="unknown kind"
			rc=1
			;;
		esac
		case $rc in
		0) gone[i]=1 ;;
		1)
			refused=$((refused + 1))
			warn "refusing to remove $kind $value -- $_TASK_WHY"
			;;
		*)
			failed=$((failed + 1))
			warn "could not remove $kind $value -- $_TASK_WHY"
			;;
		esac
	done
	if ((units)); then
		systemctl daemon-reload >/dev/null 2>&1 || warn "systemctl daemon-reload failed"
	fi
	# Rewrite the manifest without what was dealt with, keeping the rest in order.
	# Into a new file beside it (mode 600, never through something already
	# there), then renamed over it: a kill half way leaves the old manifest or the
	# new one whole, never one that has lost the other tasks' lines.
	if ((n > 0)) && [[ -f $m && ! -L $m ]]; then
		tmp=$m.new.$$
		rm -f -- "$tmp"
		if ! (
			umask 077
			set -o noclobber
			for ((i = 0; i < n; i++)); do
				[[ -z ${gone[i]:-} ]] || continue
				[[ -n ${lines[i]//[[:space:]]/} ]] || continue
				printf '%s\n' "${lines[i]}"
			done >"$tmp"
		) || ! mv -f -- "$tmp" "$m"; then
			rm -f -- "$tmp"
			warn "$id: could not rewrite $m; it still lists what was removed"
			return 1
		fi
	fi
	task_state_cleanup
	if ((refused + failed > 0)); then
		warn "$id: $refused refused and $failed failed; those lines are still in $m"
		return 1
	fi
	return 0
}
