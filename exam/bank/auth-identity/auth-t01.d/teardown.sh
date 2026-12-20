#!/usr/bin/env bash
#
# Exam task auth-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the account, the unit file and the unit, and the drop-in.
# The standard teardown removes those. It does not know that somebody fixing
# the rule may have written it somewhere else beside it, under another name
# (a visudo temporary, or an llwl-exam-ops.fixed beside the original), and a
# sudoers file left behind is a grant left behind. So after it, any file in
# /etc/sudoers.d called llwl-exam-ops* goes too, but only when this task's own
# drop-in is on record, which is what says the namespace was ours.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

DROPIN=/etc/sudoers.d/llwl-exam-ops

need_linux
need_root

# Asked before the standard teardown, which rewrites the manifest.
owned=no
m=$(task_manifest_file)
if [[ -f $m ]] && grep --quiet --line-regexp --fixed-strings -- "${EXAM_TASK_ID:-standalone} path $DROPIN" "$m"; then
	owned=yes
fi

rc=0
task_teardown_standard || rc=$?

if [[ $owned == yes ]]; then
	for f in "$DROPIN"*; do
		[[ -e $f || -L $f ]] || continue
		if task_path_allowed "$f" && task_parent_is_real "$f"; then
			info "removing $f (a sudoers file left beside the task's own)"
			rm -f -- "$f"
		else
			warn "leaving $f alone: it is not somewhere this task may delete from"
		fi
	done
fi

exit "$rc"
