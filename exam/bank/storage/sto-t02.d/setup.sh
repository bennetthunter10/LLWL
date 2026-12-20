#!/usr/bin/env bash
#
# Exam task sto-t02 -- setup. Runs as root, through the exam runner.
#
# Plants a volume that has run out of room while a service is using it:
#
#   * a 192 MB sparse image file in the task's state directory, attached to a
#     loop device, is the only physical volume of a new volume group,
#     llwlexamvg, with room to spare (about 128 MB of free extents);
#   * one logical volume, data, 64 MB, holds an ext4 filesystem (no blocks
#     reserved for root, so "full" means full) mounted at /mnt/llwl-exam-data;
#   * llwl-exam-ingest.service has a log file on the volume open, and keeps it
#     open for as long as it runs; it tries to append to it every two seconds;
#   * a filler file takes every remaining block, and the writes fail.
#
# The service is what makes "online" mean something: the volume cannot be
# unmounted while it is open, and the checker looks for the service's own open
# file to prove nothing was unmounted and mounted again.
#
# LVM and loop devices belong to the machine's kernel, not to its files, so the
# order is: decide what is already somebody else's, write everything down in the
# manifest, then create. Idempotent: from a solved task (the volume has been
# extended, and ext4 cannot shrink online) it takes the whole stack apart with
# the same function teardown uses and builds it again from nothing.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

LV=data
SCRIPT=$TASKDIR/ingest.sh
UNIT_FILE=/etc/systemd/system/$UNIT
NOTE=vg=$VG
# Where an edit of the unit can land besides the unit file itself.
EDIT_PATHS=(
	"$UNIT_FILE.d"
	"/run/systemd/system/$UNIT"
	"/run/systemd/system/$UNIT.d"
)

need_linux
need_root
for c in systemctl losetup pvcreate vgcreate lvcreate udevadm seq mkfs.ext4 truncate sha256sum dd mountpoint; do
	need_cmd "$c"
done
have_lvm || die "LVM is not installed (apt install lvm2)."

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

for p in "$TASKDIR" "$MNT" "$UNIT_FILE" "${EDIT_PATHS[@]}"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
for p in "$TASKDIR" "$MNT"; do
	if [[ -L $p ]] || { [[ -e $p ]] && [[ ! -d $p ]]; }; then
		die "$p is not a plain directory. Move it aside, then start the task again."
	fi
done
fragment=$(systemctl show --property=FragmentPath --value -- "$UNIT" 2>/dev/null || true)
if [[ -n $fragment && $fragment != "$UNIT_FILE" ]]; then
	die "a unit called $UNIT is already defined in $fragment. Remove it, then start the task again."
fi
state=0
vg_exists "$VG" || state=$?
case $state in
0)
	if ! task_manifest_has note "$NOTE"; then
		die "a volume group named $VG already exists and this task did not create it. Rename or remove it, then start the task again."
	fi
	;;
2) die "cannot ask LVM about volume groups." ;;
esac
if ((state != 0)); then
	for p in /dev/mapper/"$VG"-*; do
		[[ ! -e $p ]] || die "$p exists without a volume group $VG: a leftover device-mapper device. Remove it (dmsetup remove), then start the task again."
	done
fi
if mountpoint -q -- "$MNT" 2>/dev/null && ! task_manifest_has note "$NOTE"; then
	die "something is mounted on $MNT and this task did not put it there."
fi

# ---------------------------------------------------------------------------
# A re-plant over a task that has run before: take the old stack apart first,
# and drop whatever the earlier fix put beside the unit file. Only what this
# task recorded is touched.
# ---------------------------------------------------------------------------

if task_manifest_has note "$NOTE"; then
	storage_release || die "could not take the earlier storage apart (see above). Fix that, then start the task again."
fi
systemctl stop -- "$UNIT" 2>/dev/null || true
systemctl reset-failed -- "$UNIT" 2>/dev/null || true
for p in "${EDIT_PATHS[@]}"; do
	if task_manifest_has path "$p" && task_path_allowed "$p" && task_parent_is_real "$p"; then
		rm -rf -- "$p"
	fi
done

# ---------------------------------------------------------------------------
# Record, then create. Parents before children: teardown walks the manifest
# backwards, so the unit goes first, then the unit file, then the mount point,
# and the state directory (and the image in it) last. The note says the volume
# group is this task's, and it goes in before anything is made.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"

task_claim path "$MNT"
[[ -d $MNT ]] || mkdir -- "$MNT"
chmod 0755 -- "$MNT"

task_claim note "$NOTE"
rm -f -- "$IMG"
truncate --size=192M -- "$IMG"
chmod 0600 -- "$IMG"
dev=$(losetup --find --show -- "$IMG")
pvcreate --yes --quiet -- "$dev" >/dev/null
vgcreate --yes --quiet -- "$VG" "$dev" >/dev/null
# The image is new and sparse, so there is nothing on it to wipe: skipping lvcreate's
# own wipe and zeroing keeps it from failing ("device not cleared") when udev is
# slow to publish the new device, which it has been on a busy machine. The
# device is waited for, then, before mkfs uses it.
lvcreate --yes --quiet --wipesignatures n --zero n --size 64M --name "$LV" -- "$VG" >/dev/null
udevadm settle --timeout=10 >/dev/null 2>&1 || true
for _ in $(seq 1 50); do
	[[ -b /dev/mapper/$VG-$LV ]] && break
	sleep 0.2
done
[[ -b /dev/mapper/$VG-$LV ]] || die "the new logical volume did not appear as /dev/mapper/$VG-$LV."
# -m 0: no blocks held back for root, so "full" is full for the service too.
mkfs.ext4 -q -m 0 -L llwlexamdata -- "/dev/mapper/$VG-$LV"
mount -- "/dev/mapper/$VG-$LV" "$MNT"
# The filesystem's own root directory, like /tmp: the checker writes to it as an
# ordinary user, and cannot delete what it did not make.
chmod 1777 -- "$MNT"

# ---------------------------------------------------------------------------
# The service. Its log file is made first and left empty.
# ---------------------------------------------------------------------------

: >"$MNT/ingest.log"
rm -f -- "$SCRIPT"
cat >"$SCRIPT" <<'INGEST'
#!/usr/bin/env bash
# The ingest service: appends a sample to its log on the volume every two
# seconds. It opens the log once, when it starts, and keeps it open (descriptor 3)
# for as long as it runs. Harmless on purpose.
set -u

log=/mnt/llwl-exam-data/ingest.log
exec 3>>"$log"
printf 'llwl-exam-ingest: up, pid %s, %s open\n' "$$" "$log"
ok=1
while :; do
	# 4 KiB a sample, so that every write needs a fresh block.
	if printf '%(%T)T %4080s\n' -1 sample >&3 2>/dev/null; then
		if ((!ok)); then
			echo "llwl-exam-ingest: writes to $log work again"
			ok=1
		fi
	elif ((ok)); then
		echo "llwl-exam-ingest: write to $log failed"
		ok=0
	fi
	sleep 2
done
INGEST
chown root:root -- "$SCRIPT"
chmod 0755 -- "$SCRIPT"
(cd -- "$TASKDIR" && sha256sum -- ingest.sh >ingest.sh.sha256)
chmod 0644 -- "$TASKDIR/ingest.sh.sha256"

task_claim path "$UNIT_FILE"
for p in "${EDIT_PATHS[@]}"; do
	task_claim path "$p"
done
rm -f -- "$UNIT_FILE"
cat >"$UNIT_FILE" <<UNITFILE
[Unit]
Description=LLWL exam task sto-t02 ingest service

[Service]
Type=simple
ExecStart=/usr/bin/env bash $SCRIPT
Restart=no
UNITFILE
chown root:root -- "$UNIT_FILE"
chmod 0644 -- "$UNIT_FILE"
task_claim unit "$UNIT"
systemctl daemon-reload
systemctl start -- "$UNIT"

pid=0
for _ in {1..40}; do
	pid=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
	if [[ $pid =~ ^[0-9]+$ ]] && ((pid > 0)) && [[ $(readlink -- "/proc/$pid/fd/3" 2>/dev/null || true) == "$MNT/ingest.log" ]]; then
		break
	fi
	pid=0
	sleep 0.25
done
((pid > 0)) || die "$UNIT never got its log open on $MNT."
# Which run of the service this is. A stop and a start give it a new one.
systemctl show --property=InvocationID --value -- "$UNIT" >"$TASKDIR/ingest.invocation"
chmod 0644 -- "$TASKDIR/ingest.invocation"

# ---------------------------------------------------------------------------
# Fill the volume. Random data, so that the checker's copy of its checksum
# cannot be satisfied by a sparse file or a file of zeros.
# ---------------------------------------------------------------------------

dd if=/dev/urandom of="$MNT/filler.bin" bs=64K status=none 2>/dev/null || true
sync -f -- "$MNT/filler.bin"
# The first pass leaves a few blocks that were only reserved for the service's
# unwritten data and are free again once it is flushed; take those too, so the
# volume is full from the first write on.
dd if=/dev/urandom of="$MNT/filler.bin" bs=4K oflag=append conv=notrunc status=none 2>/dev/null || true
sync -f -- "$MNT/filler.bin"
(cd -- "$MNT" && sha256sum -- filler.bin) >"$TASKDIR/filler.sha256"
chmod 0644 -- "$TASKDIR/filler.sha256"
# The size the filesystem has now, in bytes, for the checker to compare.
stat -f -c '%b %S' -- "$MNT" | awk '{ printf "%d\n", $1 * $2 }' >"$TASKDIR/orig-bytes"
chmod 0644 -- "$TASKDIR/orig-bytes"

# ---------------------------------------------------------------------------
# Did it plant what it should? No room, a service that says so, free extents.
# ---------------------------------------------------------------------------

avail=$(stat -f -c '%a' -- "$MNT")
if ((avail > 8)); then
	die "$MNT still has $avail free blocks after the filler; the task did not plant."
fi
free=$(vg_free_extents "$VG")
if ((free < 8)); then
	die "$VG has only $free free extents; the task did not plant."
fi
failed=no
for _ in {1..30}; do
	# In a variable first: grep -q ends a pipeline early and pipefail then
	# reports the writer's SIGPIPE as a failure.
	# This run of the unit only (matched on its invocation ID), not the lines an
	# earlier run left in the journal.
	log=$(journalctl "_SYSTEMD_INVOCATION_ID=$(<"$TASKDIR/ingest.invocation")" --output cat --no-pager --lines 50 2>/dev/null || true)
	if grep -Fq "llwl-exam-ingest: write to $MNT/ingest.log failed" <<<"$log"; then
		failed=yes
		break
	fi
	sleep 0.5
done
[[ $failed == yes ]] || die "$UNIT is not failing to write, so the task did not plant."
