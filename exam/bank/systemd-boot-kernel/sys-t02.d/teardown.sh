#!/usr/bin/env bash
#
# Exam task sys-t02 -- teardown. Runs as root, through the exam runner.
#
# Two things the standard teardown cannot do:
#
#   * put vm.swappiness back. The kernel value is not a file, so it is not in
#     the manifest as a path; setup wrote it as a note, and the standard teardown
#     discards notes. It is read first, set back, and if setting it back fails the
#     note is written again, so the original is not lost and the leftover state
#     directory shows that something is still owed.
#   * report, never delete, what the learner put somewhere else. The manifest
#     lists exactly one file, /etc/sysctl.d/llwl-exam-swappiness.conf, and that is
#     all the standard teardown removes. A fix in any other file (another name in
#     /etc/sysctl.d, /etc/sysctl.conf) is the learner's own change to a file this
#     task did not make; it stays, and is named.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

KEY=vm.swappiness
PROC=/proc/sys/vm/swappiness
NOTE=swappiness-original=

need_linux
need_root
need_cmd sysctl

original=$(task_note_get "$NOTE" || true)
[[ $original =~ ^[0-9]+$ ]] || original=""
rc=0

# The kernel first: it is the one thing here that outlives the machine's files.
restored=yes
if [[ -n $original ]]; then
	current=$(<"$PROC")
	if [[ $current == "$original" ]]; then
		info "$KEY is already $original"
	else
		info "putting $KEY back to $original (it is $current)"
		if ! sysctl -w "$KEY=$original" >/dev/null 2>&1 || [[ $(<"$PROC") != "$original" ]]; then
			warn "could not set $KEY back to $original; it reads $(<"$PROC")."
			restored=no
			rc=1
		fi
	fi
fi

task_teardown_standard || rc=$?

# The standard teardown has dropped the note. If the value is still owed, write
# it down again so that nothing forgets.
if [[ $restored == no ]]; then
	task_manifest_add note "$NOTE$original" || warn "the original value of $KEY was $original; write it down, it is not in the manifest any more."
fi

# Whatever still sets the key on disk was not made by this task.
others=$(files_setting_key)
if [[ -n $others ]]; then
	while IFS= read -r f; do
		warn "left in place: $f sets $KEY; this task did not create it, so it is not removed."
	done <<<"$others"
fi

exit "$rc"
