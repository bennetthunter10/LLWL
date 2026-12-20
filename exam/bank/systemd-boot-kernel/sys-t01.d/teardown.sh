#!/usr/bin/env bash
#
# Exam task sys-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the directory, the unit file, the places a drop-in or a
# runtime copy could have been put, and the unit. Walking it backwards stops the
# unit first (and resets its failed state), then removes what it ran from. The
# standard teardown knows how, and copes with a setup that only got part way and
# with a unit file the learner deleted. A unit that restarts itself would be a
# surprise here, so afterwards this checks that the unit and its process are
# really gone.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

UNIT=llwl-exam-flaky.service

need_linux
need_root

rc=0
task_teardown_standard || rc=$?

state=$(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null || true)
case $state in
'' | inactive) ;;
*)
	warn "$UNIT is still '$state' after teardown."
	rc=1
	;;
esac

exit "$rc"
