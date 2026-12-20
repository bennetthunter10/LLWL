#!/usr/bin/env bash
#
# Exam task sto-t02 -- teardown. Runs as root, through the exam runner.
#
# LVM and loop devices belong to the machine's kernel, so this is the one
# teardown whose mistakes outlive the machine's files. The order is fixed:
#
#   1. storage_release (lib.sh): stop the service that has the volume open,
#      unmount it, remove the volume group, detach the loop device. It acts on
#      the volume group only if vg_is_ours says so (the name llwlexamvg AND every
#      physical volume on a loop device backed by this task's image), and on loop
#      devices only by their backing file, so the number a device has does not
#      matter. A learner who extended the volume, unmounted it or deleted it
#      changes none of that;
#   2. only if that finished cleanly, the standard teardown, which removes the
#      unit, its file, the mount point and the state directory with the image in
#      it. If the storage could not be released the image must not be deleted
#      while a loop device still has it, so nothing else is touched and the
#      manifest keeps everything for the next try.
#
# It acts at all only if the manifest says setup got as far as claiming the
# volume group: without that note nothing was created, and a group of that name
# is somebody else's.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

if task_manifest_has note "vg=$VG"; then
	if ! storage_release; then
		warn "the storage of this task could not be taken apart; nothing else was removed. Fix the cause (see above) and run the teardown again."
		exit 1
	fi
elif vg_exists "$VG"; then
	warn "a volume group named $VG exists, and this task has no record of creating it; leaving it alone."
fi

rc=0
task_teardown_standard || rc=$?
exit "$rc"
