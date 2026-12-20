#!/usr/bin/env bash
#
# Exam task sto-t02 -- checker. Run as yourself, not with sudo.
#
# Behavioural: the proof that the volume has room is writing to it. The learner
# writes an 8 MB file, bigger than the free space the volume had (none), and the
# file has to land. The rest rejects every way of getting there that is not
# "grow the volume it is on, while it stays mounted":
#
#   * what is mounted on /mnt/llwl-exam-data is still the one ext4 filesystem on
#     the one logical volume llwlexamvg/data, with nothing mounted over it, so a
#     tmpfs or a new volume on top does not count;
#   * the filler file is there and byte for byte the same (its checksum was
#     recorded at setup, and it is random, so a sparse or shortened copy fails),
#     so freeing room by deleting it does not count;
#   * the filesystem is bigger than it was, so it grew rather than being cleared;
#   * the ingest service is still the run it was (its InvocationID has not
#     changed: it was not stopped and started), its script is unchanged, and its
#     open log file is on the mount that is mounted now. A volume that was
#     unmounted and mounted again has a new mount ID, and the service's open
#     file is still on the old one; a lazy unmount leaves the same trace. Mount
#     IDs are reused, which is why the service's descriptor is looked at and not
#     just a number recorded at setup.
#
# Root is needed to read three things (the volume's metadata, and the service's
# open files), and only to read: lvs, cat and readlink, nothing else.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"
# mountinfo_rows, for lib.sh
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

LV=data
TESTBYTES=8
SCRATCH=$MNT/llwl-exam-check.$$

need_linux
need_cmd systemctl
need_cmd sha256sum
refuse_root

if ! sudo -n true 2>/dev/null; then
	info "This checker has to read LVM metadata and a system service's open files, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

cleanup() { rm -f -- "$SCRATCH" 2>/dev/null || true; }
trap cleanup EXIT

section "the volume at $MNT"

# --- what is mounted there -----------------------------------------------------

mounts=$(mount_info "$MNT")
count=0
[[ -z $mounts ]] || count=$(wc -l <<<"$mounts" | tr -d ' ')
if ((count == 0)); then
	fail "nothing is mounted at $MNT"
	finish || exit 1
elif ((count > 1)); then
	fail "$count filesystems are mounted at $MNT, one over another"
	finish || exit 1
fi
read -r mount_id fstype source <<<"$mounts"
if [[ $fstype == ext4 && $source == "/dev/mapper/$VG-$LV" ]]; then
	pass "$MNT is the ext4 filesystem on logical volume $VG/$LV"
else
	fail "$MNT is $fstype from $source, not the ext4 filesystem on $VG/$LV"
	finish || exit 1
fi
if sudo -n lvs --noheadings --options lv_name -- "$VG/$LV" >/dev/null 2>&1; then
	pass "logical volume $VG/$LV exists"
else
	fail "logical volume $VG/$LV does not exist"
fi

# --- is it still the same volume, with the same things on it -------------------

if [[ -r $TASKDIR/filler.sha256 ]] && (cd -- "$MNT" && sha256sum --check --status "$TASKDIR/filler.sha256") 2>/dev/null; then
	pass "the filler file on the volume is unchanged"
else
	fail "the filler file $MNT/filler.bin has been changed, shortened or removed"
fi

orig=$(cat -- "$TASKDIR/orig-bytes" 2>/dev/null || echo 0)
now=$(stat -f -c '%b %S' -- "$MNT" | awk '{ printf "%d\n", $1 * $2 }')
if [[ $orig =~ ^[0-9]+$ ]] && ((orig > 0 && now > orig)); then
	pass "the filesystem is bigger than it was ($now bytes, was $orig)"
else
	fail "the filesystem is not bigger than it was ($now bytes, was $orig)"
fi

# --- the service that has the volume open --------------------------------------

load=$(systemctl show --property=LoadState --value -- "$UNIT" 2>/dev/null || true)
active=$(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null || true)
if [[ $load == loaded && $active == active ]]; then
	pass "$UNIT is running"
else
	fail "$UNIT is not running (it is ${load:-unknown}, ${active:-unknown}); it has to keep running"
fi
invocation=$(systemctl show --property=InvocationID --value -- "$UNIT" 2>/dev/null || true)
if [[ -r $TASKDIR/ingest.invocation && -n $invocation && $invocation == "$(cat -- "$TASKDIR/ingest.invocation")" ]]; then
	pass "$UNIT is the same run as before: it was not stopped or restarted"
else
	fail "$UNIT is not the run that was going when you started: it was stopped and started, or replaced"
fi
if (cd -- "$TASKDIR" && sha256sum --check --status ingest.sh.sha256) 2>/dev/null; then
	pass "the service's script is unchanged"
else
	fail "the service's script $TASKDIR/ingest.sh has been changed or removed"
fi
pid=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
[[ $pid =~ ^[0-9]+$ ]] || pid=0
if ((pid > 0)); then
	target=$(sudo -n readlink -- "/proc/$pid/fd/3" 2>/dev/null || true)
	held=$(sudo -n cat -- "/proc/$pid/fdinfo/3" 2>/dev/null | sed -n 's/^mnt_id:[[:space:]]*//p' || true)
	if [[ $target != "$MNT/ingest.log" ]]; then
		fail "the service no longer has $MNT/ingest.log open"
	elif [[ $held == "$mount_id" ]]; then
		pass "the service's open log is on the mount that is mounted now: nothing was unmounted under it"
	else
		fail "the service's open log is on an earlier mount of the volume, not the one mounted now: it was unmounted and mounted again"
	fi
else
	fail "the service has no process, so nothing is holding the volume open"
fi

# --- the write -------------------------------------------------------------------

if err=$(timeout 30 dd if=/dev/zero of="$SCRATCH" bs=1M count=$TESTBYTES conv=fsync status=none 2>&1); then
	size=$(stat -c '%s' -- "$SCRATCH" 2>/dev/null || echo 0)
	if ((size == TESTBYTES * 1024 * 1024)); then
		pass "a ${TESTBYTES} MB file was written to $MNT"
	else
		fail "a ${TESTBYTES} MB file was written to $MNT, but it came out $size bytes"
	fi
else
	fail "writing a ${TESTBYTES} MB file to $MNT failed: ${err:-no message}"
fi

finish
