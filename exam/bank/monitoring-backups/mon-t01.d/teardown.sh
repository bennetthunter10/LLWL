#!/usr/bin/env bash
#
# Exam task mon-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the account, the directory (script, data and report), the
# environment file, the unit file, the places a drop-in could have been put, and
# the unit. The standard teardown removes those, newest first. It does not know
# that somebody fixing the settings may have saved a copy beside the environment
# file (llwl-exam-report.env.bak and the like), so after it, any file in /etc
# called llwl-exam-report.env* goes too, but only when this task's own
# environment file is on record, which is what says the name was ours.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

ENVFILE=/etc/llwl-exam-report.env

need_linux
need_root

# Asked before the standard teardown, which rewrites the manifest.
owned=no
if task_manifest_has path "$ENVFILE"; then owned=yes; fi

rc=0
task_teardown_standard || rc=$?

if [[ $owned == yes ]]; then
	for f in "$ENVFILE"*; do
		[[ -f $f || -L $f ]] || continue
		if task_path_allowed "$f" && task_parent_is_real "$f"; then
			info "removing $f (a copy left beside the task's own)"
			rm -f -- "$f"
		else
			warn "leaving $f alone: it is not somewhere this task may delete from"
		fi
	done
fi

exit "$rc"
