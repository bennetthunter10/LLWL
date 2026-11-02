#!/usr/bin/env bash
#
# LLWL lab 3 -- Bennett's answer.
#
#     sudo ./solutions/bennett.sh
#
# Read this after you are green, not before, and then argue with it.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../lib/common.sh
source "$HERE/../../lib/common.sh"

need_linux
need_root

IMAGE=/var/lib/llwl-storage.img
VG=llwlvg
ROOT=/srv/llwl-storage

# --- Tier 1: the tools ------------------------------------------------------

if ! { command -v vgs && command -v parted && command -v lsof; } >/dev/null 2>&1; then
	DEBIAN_FRONTEND=noninteractive apt-get install -y lvm2 parted lsof >/dev/null
fi

# --- Tier 2: the stack ------------------------------------------------------

# Attach the image with partition devices (-P). Reuse it if it is attached.
dev=$(loop_device_for "$IMAGE" | head -n1 || true)
[[ -n $dev ]] || dev=$(losetup --find --show --partscan "$IMAGE")

# Two partitions: the volume group has to span two physical volumes.
if [[ ! -b ${dev}p1 ]]; then
	parted --script "$dev" mklabel gpt mkpart one 1MiB 127MiB mkpart two 127MiB 255MiB
	partprobe "$dev" || true
	for _ in {1..50}; do
		[[ -b ${dev}p1 && -b ${dev}p2 ]] && break
		sleep 0.1
	done
fi

if ! vg_exists "$VG"; then
	pvcreate -y "${dev}p1" "${dev}p2"
	vgcreate "$VG" "${dev}p1" "${dev}p2"
fi

# The volumes are deliberately smaller than the group. The spare room is what
# lets you grow a volume later for a real reason, and tier 4 checks it is
# still there.
#
# -Zn -Wn and the wait for the node: on OrbStack's shared kernel a cold
# device-mapper intermittently fails lvcreate with "device not cleared". That
# is an artefact of this test machine, not a lesson, and settling udev does
# not cure it.
for spec in alpha:100M beta:60M; do
	lv=${spec%%:*}
	if ! lv_exists "$VG" "$lv"; then
		lvcreate -Zn -Wn --yes --name "$lv" --size "${spec#*:}" "$VG"
	fi
	for _ in {1..100}; do
		[[ -b /dev/$VG/$lv ]] && break
		sleep 0.1
	done
	[[ -b /dev/$VG/$lv ]] || die "/dev/$VG/$lv never appeared"
	if [[ $(blkid -o value -s TYPE "/dev/$VG/$lv" 2>/dev/null || true) != ext4 ]]; then
		mkfs.ext4 -q "/dev/$VG/$lv"
	fi
done

# --- Tier 3: mounts and ownership -------------------------------------------

# Mount units rather than fstab lines. The unit's name has to be the escaped
# mount path, which systemd-escape works out.
for lv in alpha beta; do
	where=$ROOT/$lv
	unit=$(systemd-escape --path --suffix=mount "$where")
	cat >"/etc/systemd/system/$unit" <<UNIT
[Unit]
Description=LLWL storage $lv

[Mount]
What=/dev/$VG/$lv
Where=$where
Type=ext4
Options=defaults,nofail

[Install]
WantedBy=local-fs.target
UNIT
done
systemctl daemon-reload
for lv in alpha beta; do
	systemctl enable --now "$(systemd-escape --path --suffix=mount "$ROOT/$lv")"
done

# A fresh filesystem is root's. The collector runs as llwlcollect.
chown llwlcollect:llwlcollect "$ROOT/alpha"

# --- Tier 4: the defect -----------------------------------------------------
#
# The cleanup job deleted the log and the collector still holds it. Restarting
# the collector makes it let go and open a new one: no space needed, nothing
# stopped for good, and the room in the volume group is still there.
systemctl reset-failed llwl-collector.service 2>/dev/null || true
systemctl restart llwl-collector.service

info "lab 3 solved. Run ./check.sh as yourself."
