#!/usr/bin/env bash
#
# LLWL lab 3 -- setup
#
# Plants the start of a storage migration: a 256 MB disk image nobody has done
# anything with, two empty directories waiting to become volumes, a collector
# that is supposed to write onto them, and a nightly cleanup job somebody wrote
# to stop the disk filling up.
#
#     sudo ./setup.sh
#
# Same two promises as the labs before it:
#   1. It only ever CREATES new paths and accounts. It never modifies anything
#      that was already on your system.
#   2. Everything is recorded in /var/lib/llwl-labs/lab3.manifest and removed
#      completely by ./teardown.sh
#
# Unlike labs 1 and 2 it installs nothing, and it does not need lvm2, parted or
# lsof to be present: the learner installs those in tier 1.
#
# Idempotent, but NOT a reset to the bare machine. Most of what a solved lab 3
# looks like is the learner's own work -- the loop device, the volume group,
# the filesystems, the mount units -- and a setup.sh that tore that down would
# be a setup.sh that destroys learner work. So a re-run from a solved lab puts
# the DEFECT back and nothing else: it restarts the collector and runs the
# cleanup job again, tier 4 goes red, and tiers 1-3 stay green. To start from
# the bare machine, run ./teardown.sh first.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

IMAGE=/var/lib/llwl-storage.img
IMAGE_SIZE=256M
VG=llwlvg
LAB_ROOT=/srv/llwl-storage
ALPHA=$LAB_ROOT/alpha
BETA=$LAB_ROOT/beta
COLLECT_USER=llwlcollect
COLLECT_SVC=llwl-collector
CLEANUP_SVC=llwl-nightly-cleanup
COLLECT_UNIT=/etc/systemd/system/$COLLECT_SVC.service
CLEANUP_UNIT=/etc/systemd/system/$CLEANUP_SVC.service
COLLECT_SCRIPT=$LAB_ROOT/collector.sh
CLEANUP_SCRIPT=$LAB_ROOT/nightly-cleanup.sh

LAB_STATE=/var/lib/llwl-labs
MANIFEST=$LAB_STATE/lab3.manifest

need_linux
need_root
# Asked for before the first change, as in lab 2: a tool missing halfway
# through leaves a half-planted lab. Note what is NOT here: nothing from lvm2.
need_cmd systemctl
need_cmd useradd
need_cmd truncate
need_cmd mountpoint

# ---------------------------------------------------------------------------
# 0. What here is already somebody else's? Decided before anything is created,
#    and before the manifest below is rewritten.
#
#    Same claim-before-destroy idea as lab 2: the manifest from an earlier
#    plant is what says the lab made a thing, and anything that exists without
#    that claim is left exactly as it is. A refusal that came after the
#    manifest was rewritten would leave a claim on somebody else's property.
# ---------------------------------------------------------------------------

claimed() {
	[[ -f $MANIFEST ]] && grep --quiet --line-regexp --fixed-strings -- "$1 $2" "$MANIFEST"
}

# Is a volume group called llwlvg this lab's? The manifest cannot say: the lab
# never creates the group, the learner does. What can say is the world itself.
# A group is this lab's if every one of its physical volumes sits on a loop
# device backed by the lab's own image. Absent: first plant. On our image: the
# learner's stack from an earlier plant, to be left alone. Anywhere else:
# somebody else's, and nothing here may build on it or let teardown near it.
#
# vg_exists is three-valued: 2 means "could not look", which is not the same as
# "not there".
vg_is_ours() {
	local pv dev ours found=no devs
	devs=$(loop_device_for "$IMAGE" 2>/dev/null || true)
	while read -r pv; do
		[[ -n $pv ]] || continue
		found=yes
		ours=no
		for dev in $devs; do
			[[ $pv == "$dev" || $pv =~ ^"$dev"p[0-9]+$ ]] && ours=yes
		done
		[[ $ours == yes ]] || return 1
	done < <(pvs --noheadings -o pv_name --select "vg_name=$VG" 2>/dev/null | tr -d ' ')
	[[ $found == yes ]]
}

vg_state=0
vg_exists "$VG" || vg_state=$?
case $vg_state in
0)
	vg_is_ours || die "a volume group named $VG already exists and its physical volumes are not on $IMAGE, so it is not this lab's. It will not build over a volume group it does not own. Rename it (sudo vgrename $VG somethingelse) and run setup.sh again."
	;;
2) die "cannot ask LVM whether $VG exists; run setup.sh as root" ;;
esac

# The lab root itself is never a filesystem of this lab's: the learner mounts on
# alpha and beta, below it. Anything mounted on it belongs to somebody else. So
# does anything mounted on alpha or beta that is not one of llwlvg's volumes,
# which are what the learner mounts there (mapper form: see fs_of).
if is_mountpoint "$LAB_ROOT"; then
	die "$LAB_ROOT is a mountpoint and this lab did not mount it. Unmount it and run setup.sh again."
fi
for m in "$ALPHA" "$BETA"; do
	if is_mountpoint "$m" && [[ $(fs_of "$m" || true) != /dev/mapper/$VG-* ]]; then
		die "$m is a mountpoint and its filesystem is not a volume of $VG. Unmount it and run setup.sh again."
	fi
done

# Paths this script is about to write. Existing and claimed: ours, a re-plant
# may replace it. Existing and unclaimed: not ours, stop.
for p in "$IMAGE" "$LAB_ROOT" "$COLLECT_UNIT" "$CLEANUP_UNIT"; do
	if [[ -e $p || -L $p ]] && ! claimed path "$p"; then
		die "$p already exists and this lab did not create it. Move it aside (sudo mv $p $p.orig) and run setup.sh again."
	fi
done
if [[ -e $IMAGE ]] && [[ ! -f $IMAGE || -L $IMAGE ]]; then
	die "$IMAGE is not a plain file. Move it aside and run setup.sh again."
fi

# Is this a re-plant over a lab that has run before? Read now, because the
# manifest is rewritten below.
REPLANT=no
[[ -f $MANIFEST ]] && REPLANT=yes

# ---------------------------------------------------------------------------
# 1. The disk image. Sparse: truncate allocates nothing, so 256 MB of "disk"
#    costs the machine a few kilobytes until something writes to it. An image
#    that already exists is left alone however it is being used -- a loop
#    device, partitions and a volume group may be sitting on it, and resizing
#    it from underneath them is how a lab destroys learner work.
# ---------------------------------------------------------------------------

mkdir -p "$LAB_STATE"
if [[ ! -e $IMAGE ]]; then
	truncate --size="$IMAGE_SIZE" "$IMAGE"
	chown root:root "$IMAGE"
	chmod 0600 "$IMAGE"
fi

# ---------------------------------------------------------------------------
# 2. The service account. A system uid and a shell that refuses logins, as in
#    lab 2. The collector runs as this account, which is what makes tier 3's
#    ownership lesson real: a fresh filesystem is root's, not theirs.
# ---------------------------------------------------------------------------

# The account is recorded in the manifest, and so deleted by teardown, only if
# this lab made it. A re-plant finds it already there because the FIRST plant
# made it, so the previous manifest's claim is carried forward; an account that
# was somebody else's before the lab ever ran is used but never claimed.
OWNS_USER=no
claimed user "$COLLECT_USER" && OWNS_USER=yes
if ! getent passwd "$COLLECT_USER" >/dev/null; then
	useradd \
		--system \
		--no-create-home \
		--home-dir /nonexistent \
		--shell /usr/sbin/nologin \
		--comment "LLWL lab 3 collector service account" \
		"$COLLECT_USER"
	OWNS_USER=yes
fi

# ---------------------------------------------------------------------------
# 3. The tree. alpha and beta are plain directories on the root filesystem, and
#    each holds a seed file that says it is about to be hidden. When the
#    learner mounts a filesystem over a directory, its old contents do not go
#    away; they stop being visible, and unmounting brings them back.
#
#    Once a filesystem is mounted on alpha or beta, that mount is the
#    learner's. Nothing below writes, chmods or chowns through it: a re-plant
#    must not put files into their filesystem or undo their chown.
# ---------------------------------------------------------------------------

mkdir -p "$ALPHA" "$BETA"
chmod 0755 "$LAB_ROOT"

seed() {
	local dir=$1 name=$2
	is_mountpoint "$dir" && return 0
	rm -f "$dir/seed.txt"
	cat >"$dir/seed.txt" <<SEED
This file lives on the ROOT filesystem, in the directory $dir.
If you can read it, nothing is mounted on $dir yet.
Once a filesystem is mounted here this file will not be visible. It has not
gone anywhere; it is underneath the mount. The real data for $name belongs
on the new volume.
SEED
	chmod 0755 "$dir"
	chmod 0644 "$dir/seed.txt"
}
seed "$ALPHA" alpha
seed "$BETA" beta

# ---------------------------------------------------------------------------
# 4. The collector and the cleanup job. Two small scripts and the units that
#    run them, in the lab root where a learner doing `ls` in tier 1 will find
#    them.
# ---------------------------------------------------------------------------

# Every file written below is removed first. A learner may have replaced one
# with a symlink -- `systemctl mask` does exactly that to a unit, pointing it at
# /dev/null -- and writing or chmod-ing through a link would reach whatever it
# points at. The names are this lab's, so removing a link at one is correct,
# and the fresh file is a regular one.
rm -f "$COLLECT_SCRIPT" "$CLEANUP_SCRIPT" "$COLLECT_UNIT" "$CLEANUP_UNIT"

cat >"$COLLECT_SCRIPT" <<'COLLECTOR'
#!/usr/bin/env bash
# collector.sh -- appends sample batches to the collector log on alpha.
#
# The log is opened ONCE and written through that descriptor for as long as the
# collector lives. When the disk fills up it does not give up: it waits and
# tries again, because a collector that exits on a full disk loses the samples
# it was about to take.
set -u

LOG=/srv/llwl-storage/alpha/collector.log
exec 3>>"$LOG" || exit 1

pad=$(printf '%*s' 96 '')
batch=''
for ((i = 0; i < 2048; i++)); do
	batch+="sample ${pad// /x}"$'\n'
done

n=0
stalled=no
while :; do
	if printf '%(%Y-%m-%dT%H:%M:%S%z)T batch %d\n%s' -1 "$n" "$batch" >&3 2>/dev/null; then
		stalled=no
		n=$((n + 1))
		sleep 0.05
	else
		if [[ $stalled == no ]]; then
			echo "collector: cannot write to $LOG (disk full?); will keep trying" >&2
			stalled=yes
		fi
		sleep 1
	fi
done
COLLECTOR

cat >"$CLEANUP_SCRIPT" <<'CLEANUP'
#!/usr/bin/env bash
# nightly-cleanup.sh -- alpha keeps filling up, and collector.log is the only
# big thing on it. Clear it out so the space comes back, and note in the journal
# how much that was.
set -eu

LOG=/srv/llwl-storage/alpha/collector.log
size=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
rm -f "$LOG"
echo "reclaimed $size bytes from collector.log"
CLEANUP

cat >"$COLLECT_UNIT" <<UNITFILE
[Unit]
Description=LLWL practice collector (lab 3)
# The collector writes onto its own volume. Until a filesystem is mounted on
# alpha there is nowhere safe to write -- alpha is then just a directory on the
# root filesystem -- so without a mount this unit does nothing at all.
ConditionPathIsMountPoint=$ALPHA

[Service]
Type=simple
User=$COLLECT_USER
Group=$COLLECT_USER
ExecStart=$COLLECT_SCRIPT
Restart=no
UNITFILE

cat >"$CLEANUP_UNIT" <<UNITFILE
[Unit]
Description=LLWL nightly cleanup of the collector log (lab 3)

[Service]
Type=oneshot
ExecStart=$CLEANUP_SCRIPT
UNITFILE

chown root:root "$COLLECT_SCRIPT" "$CLEANUP_SCRIPT" "$COLLECT_UNIT" "$CLEANUP_UNIT"
chmod 0755 "$COLLECT_SCRIPT" "$CLEANUP_SCRIPT"
chmod 0644 "$COLLECT_UNIT" "$CLEANUP_UNIT"

# ---------------------------------------------------------------------------
# 5. Manifest. Only what setup.sh itself created. The loop device, partitions,
#    volume group, logical volumes and mounts are the learner's, and are not
#    recorded: the lab owns the image, and teardown.sh decides what sits on it
#    by asking the system (section 0's test), not by reading a note.
# ---------------------------------------------------------------------------

user_line=""
[[ $OWNS_USER == yes ]] && user_line="user $COLLECT_USER"
rm -f "$MANIFEST"
cat >"$MANIFEST" <<MANIFESTEOF
# LLWL lab 3 manifest -- every object this lab owns, in creation order.
# teardown.sh removes these in reverse. Kinds: path, unit, user.
path $IMAGE
path $LAB_ROOT
path $COLLECT_UNIT
path $CLEANUP_UNIT
unit $COLLECT_SVC.service
unit $CLEANUP_SVC.service
$user_line
MANIFESTEOF
chmod 0644 "$MANIFEST"

systemctl daemon-reload

# ---------------------------------------------------------------------------
# 6. Re-arming the defect. On a first plant there is nothing to do: the
#    collector is stopped, disabled and, with no mount, could not start anyway.
#
#    On a re-plant with the learner's volume in place, put the defect back
#    without touching the stack: restart the collector, so it holds a fresh log
#    open, then run the cleanup job, which deletes that log out from under it.
# ---------------------------------------------------------------------------

if [[ $REPLANT == yes ]] && is_mountpoint "$ALPHA"; then
	# Clear systemd's start-rate limit first: back-to-back re-plants are legal.
	systemctl reset-failed "$COLLECT_SVC.service" 2>/dev/null || true
	systemctl restart "$COLLECT_SVC.service" || warn "the collector would not start; tier 4 will fail until it does"
	if systemctl is-active --quiet "$COLLECT_SVC.service"; then
		# The unit has started once the process is forked; it holds the log
		# open a moment later. Cleanup has to run after that, or it deletes a
		# log nobody is writing and the defect is not armed. Held open means
		# a descriptor of the collector's own points at the log, and the log
		# is not empty, so the cleanup has something to report.
		collector_pid=$(systemctl show --property=MainPID --value "$COLLECT_SVC.service")
		for _ in {1..50}; do
			if [[ -s $ALPHA/collector.log ]] && [[ $collector_pid -gt 0 ]]; then
				for fd in /proc/"$collector_pid"/fd/*; do
					[[ $(readlink -- "$fd" 2>/dev/null) == "$ALPHA/collector.log" ]] && break 2
				done
			fi
			sleep 0.1
		done
	fi
	systemctl start "$CLEANUP_SVC.service" >/dev/null || warn "the cleanup job failed; check with: journalctl -u $CLEANUP_SVC"
fi

# ---------------------------------------------------------------------------
# 7. Briefing. Last, so it only prints after every step above has succeeded.
# ---------------------------------------------------------------------------

cat <<BRIEF

${C_BOLD}Lab 3 is planted.${C_OFF}

  The collector has outgrown the root filesystem. Ops has left a 256 MB disk
  image at $IMAGE and wants the collector's data on storage of its
  own, so that one filling up cannot take the machine down with it.

  Start here:
      ./check.sh 1
      df -h $LAB_ROOT
      ls -l $IMAGE

  Read ./README.md for the tiers. Nothing here installs software for you:
  tier 1 asks you to install lvm2, parted and lsof yourself.

  Undo everything at any time with:  sudo ./teardown.sh

BRIEF
