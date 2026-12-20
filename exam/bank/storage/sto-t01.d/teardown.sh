#!/usr/bin/env bash
#
# Exam task sto-t01 -- teardown. Runs as root, through the exam runner.
#
# The standard teardown removes the mount point, the temporary fstab file and
# the state directory. What it cannot do is take the task's lines out of
# /etc/fstab, so that comes first, through fstab_rewrite (lib.sh):
#
#   * it acts only if the manifest holds the note setup wrote BEFORE it first
#     touched the file, which is what says the lines are the task's;
#   * it removes the marker comment, the planted line (exact match) and any live
#     entry for /mnt/llwl-exam-archive however the learner edited it (nofail
#     added, device changed), and a commented-out copy of the entry; everything
#     else in the file is kept, in order, byte for byte;
#   * the new file is built beside the real one, checked, and renamed into place.
#
# If the file cannot be fixed the note is written back, so the manifest still
# says something is owed. A mount the learner left on the mount point is
# unmounted first (plain umount, never lazy or forced); if it will not go the
# directory stays and that is reported.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

FSTAB=/etc/fstab
TASKDIR=$EXAM_STATE_DIR/sto-t01
BACKUP=$TASKDIR/fstab.before
NEWFILE=/etc/llwl-exam-fstab.new
NOTE=fstab-line=

need_linux
need_root
need_cmd findmnt

rc=0
fstab_owed=no

# Read before the standard teardown, which drops every note.
recorded=$(task_note_get "$NOTE" || true)

if [[ -n $recorded ]]; then
	if [[ $recorded != "$LINE" ]]; then
		warn "the manifest records an fstab line this task does not plant ($recorded); not touching $FSTAB."
		fstab_owed=yes
		rc=1
	elif [[ ! -e $FSTAB ]]; then
		warn "$FSTAB does not exist; there is nothing to remove."
	elif ! fstab_has_ours "$FSTAB"; then
		info "$FSTAB holds none of this task's lines; nothing to remove."
	else
		info "removing this task's lines from $FSTAB"
		# The copy of the file as it was just before the swap goes in the state
		# directory; a learner who deleted that directory should not stop the
		# repair (the manifest says it is the task's to make).
		if [[ ! -d $TASKDIR ]] && task_manifest_has path "$TASKDIR"; then mkdir -p -- "$TASKDIR"; fi
		if ! fstab_rewrite "$FSTAB" "$BACKUP" "$NEWFILE"; then
			warn "could not take the task's lines out of $FSTAB; it is unchanged. Remove the lines for $MNT yourself."
			fstab_owed=yes
			rc=1
		fi
	fi
elif [[ -f $FSTAB ]]; then
	# No record of ever planting: not ours to edit, but say what is there.
	while IFS= read -r line || [[ -n $line ]]; do
		if fstab_is_ours "$line"; then
			warn "left in place: $FSTAB has '$line', and this task has no record of writing it."
		fi
	done <"$FSTAB"
fi

# A filesystem somebody mounted on the mount point (to test the entry, say).
if mountpoint -q -- "$MNT" 2>/dev/null; then
	info "unmounting $MNT"
	umount -- "$MNT" || warn "could not unmount $MNT; something is probably using it."
fi

# systemd made a mount unit from the line the next time it reloaded. With the
# line gone it should not linger as a loaded, failed unit.
if [[ $fstab_owed == no && -n $recorded ]] && command -v systemd-escape >/dev/null 2>&1; then
	unit=$(systemd-escape --path --suffix=mount "$MNT")
	if [[ $(systemctl show --property=LoadState --value -- "$unit" 2>/dev/null || true) == loaded ]]; then
		systemctl daemon-reload >/dev/null 2>&1 || warn "systemctl daemon-reload failed"
		systemctl reset-failed -- "$unit" >/dev/null 2>&1 || true
	fi
fi

task_teardown_standard || rc=$?

# The standard teardown has dropped the note. If /etc/fstab still holds task
# lines, write it down again so that nothing forgets.
if [[ $fstab_owed == yes && -n $recorded ]]; then
	task_manifest_add note "$NOTE$recorded" || warn "write down that $FSTAB still holds the task's lines; the manifest could not take it."
fi

exit "$rc"
