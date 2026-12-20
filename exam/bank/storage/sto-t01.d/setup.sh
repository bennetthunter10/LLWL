#!/usr/bin/env bash
#
# Exam task sto-t01 -- setup. Runs as root, through the exam runner.
#
# Plants an /etc/fstab entry that would stop the machine booting if its disk
# were not there:
#
#   * /mnt/llwl-exam-archive is a new, empty directory;
#   * two lines are appended to /etc/fstab: a marker comment, and an entry for a
#     disk (by a UUID no disk carries) at that directory, WITHOUT nofail.
#
# /etc/fstab is the one file here that is not the task's own, so the order is:
# decide what is already somebody else's, write it all down in the manifest, and
# only then touch the file, through fstab_rewrite (lib.sh), which builds the new
# file beside the old one, proves the differences are task lines, and renames it
# into place. Idempotent: from a solved task it removes the old lines, however
# the learner edited them, and appends the planted ones again.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

FSTAB=/etc/fstab
TASKDIR=$EXAM_STATE_DIR/sto-t01
BACKUP=$TASKDIR/fstab.before
# Where the new fstab is built. Beside the real one (same filesystem, so the
# final rename is atomic) and named llwl-exam-*, so the manifest may list it and
# a setup that dies half way has teardown remove it.
NEWFILE=/etc/llwl-exam-fstab.new
NOTE=fstab-line=

need_linux
need_root
need_cmd findmnt
need_cmd diff

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is changed.
# ---------------------------------------------------------------------------

if [[ ! -f $FSTAB || -L $FSTAB ]]; then
	die "$FSTAB is not a plain file, so this task cannot edit it safely."
fi
for p in "$TASKDIR" "$MNT" "$NEWFILE"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
if [[ -L $TASKDIR ]] || { [[ -e $TASKDIR ]] && [[ ! -d $TASKDIR ]]; }; then
	die "$TASKDIR is not a plain directory. Move it aside, then start the task again."
fi
if [[ -L $MNT ]] || { [[ -e $MNT ]] && [[ ! -d $MNT ]]; }; then
	die "$MNT is not a plain directory. Move it aside, then start the task again."
fi
# A line of $FSTAB that this task would remove must be one it wrote: the
# manifest says whether an earlier run did. Otherwise it is somebody's own.
if ! task_note_get "$NOTE" >/dev/null; then
	theirs=""
	while IFS= read -r line || [[ -n $line ]]; do
		if fstab_is_ours "$line"; then theirs+="$line"$'\n'; fi
	done <"$FSTAB"
	if [[ -n $theirs ]]; then
		die "$FSTAB already has lines for $MNT that this task did not write: ${theirs//$'\n'/ | }Remove them, then start the task again."
	fi
fi
if [[ -e /dev/disk/by-uuid/$UUID ]]; then
	die "a disk with UUID $UUID exists on this machine, so the entry would not be for a missing disk. The task cannot run here."
fi
if broken=$(fstab_foreign_unparsable "$FSTAB"); then
	die "$FSTAB has lines findmnt cannot parse (${broken//$'\n'/ | }). Fix them first: this task will not edit a file that is already broken."
fi

# ---------------------------------------------------------------------------
# Record, then create, then edit. Parents before children: teardown walks the
# manifest backwards, so the temporary file and the mount point go first and the
# state directory last.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"

task_claim path "$MNT"
[[ -d $MNT ]] || mkdir -- "$MNT"
chmod 0755 -- "$MNT"

task_claim path "$NEWFILE"
# The line itself goes into the manifest before $FSTAB is touched: if anything
# dies from here on, teardown knows /etc/fstab holds task lines to take out.
task_claim note "$NOTE$LINE"

fstab_rewrite "$FSTAB" "$BACKUP" "$NEWFILE" "$MARKER" "$LINE"

# ---------------------------------------------------------------------------
# Did it plant what it should? The entry is there once, and lacks nofail.
# ---------------------------------------------------------------------------

entries=$(fstab_live_entries "$FSTAB")
if [[ $entries != "$LINE" ]]; then
	die "$FSTAB does not hold exactly the planted entry for $MNT after the edit; run the teardown and look at the file."
fi
if ! fstab_lines_missing_nofail "[[:space:]]$MNT([[:space:]]|\$)" "$FSTAB" >/dev/null; then
	die "the planted entry has nofail; the task did not plant."
fi
