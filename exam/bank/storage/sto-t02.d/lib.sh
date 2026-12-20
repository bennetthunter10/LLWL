# shellcheck shell=bash
#
# Helpers for exam task sto-t02. Source this file, don't execute it. Setup,
# teardown and the checker share the names. Setup (when it re-plants over a
# solved task) and teardown share the one function that takes the storage stack
# apart, so there is a single place that decides what is the task's.
#
# Everything here sits on exercises/lib/common.sh (vg_exists, vg_is_ours,
# loop_device_for, ...), which the caller has already sourced.

STATE=${EXAM_STATE_DIR:-/var/lib/llwl-exam}
TASKDIR=$STATE/sto-t02
IMG=$TASKDIR/disk.img
VG=llwlexamvg
MNT=/mnt/llwl-exam-data
UNIT=llwl-exam-ingest.service

# mount_info PATH -- "ID FSTYPE SOURCE" for every mount whose mount point is PATH,
# oldest first, so the last line is what a process looking at PATH sees. From
# /proc/self/mountinfo, which anyone may read. A line is "ID PARENT MAJ:MIN ROOT
# POINT OPTIONS [optional fields] - FSTYPE SOURCE SUPEROPTIONS".
mount_info() {
	local line left right id _parent _majmin _root point _opts fstype source _super
	while IFS= read -r line; do
		left=${line%% - *}
		right=${line#* - }
		read -r id _parent _majmin _root point _opts <<<"$left"
		[[ $point == "$1" ]] || continue
		read -r fstype source _super <<<"$right"
		printf '%s %s %s\n' "$id" "$fstype" "$source"
	done </proc/self/mountinfo
	return 0
}

# our_mount_targets -- every place a filesystem from one of this task's logical
# volumes is mounted, whatever the learner mounted it as. Read from
# /proc/self/mountinfo by source name, which is how the mapper names them.
our_mount_targets() {
	local line left right _id _parent _majmin _root point _opts fstype source _super
	while IFS= read -r line; do
		left=${line%% - *}
		right=${line#* - }
		read -r _id _parent _majmin _root point _opts <<<"$left"
		read -r fstype source _super <<<"$right"
		case $source in
		/dev/mapper/"$VG"-* | /dev/"$VG"/*) printf '%s\n' "$point" ;;
		esac
	done </proc/self/mountinfo
	return 0
}

# storage_release -- take the task's storage stack apart: stop the service that
# holds the volume, unmount it, remove the volume group, detach the loop device.
# Returns 0 when nothing of it is left, 1 when something was refused or would
# not go (each said on stderr). Safe after a partial setup, after the learner
# extended, unmounted or deleted things, and when the loop device is not the one
# it was.
#
# What decides that a thing is the task's, in order:
#   * mounts: only a mount whose source is a logical volume of the group
#     llwlexamvg, or one at the task's own mount point;
#   * the group: vg_is_ours, i.e. its name AND every physical volume sits on a
#     loop device backed by the task's image file. A group with the right name
#     on any other disk is left alone;
#   * loop devices: only those whose backing file is the task's image.
# Plain umount, never lazy or forced, and no process is killed: if something is
# using the volume, that is reported and nothing further is removed.
storage_release() {
	local rc=0 t dev name i ours=1 vgstate=0
	# The service has a file on the volume open; it goes first.
	systemctl stop -- "$UNIT" >/dev/null 2>&1 || true

	# Our group, when it is ours, tells us which mounts are ours.
	if have_lvm; then
		vg_exists "$VG" || vgstate=$?
		if ((vgstate == 0)); then
			ours=0
			vg_is_ours "$VG" "$IMG" || ours=$?
		fi
	else
		vgstate=1
	fi

	# Mounts, newest layer first at each mount point (umount takes one layer at a
	# time). At most eight, so that a mount that will not go cannot loop forever.
	for ((i = 0; i < 8; i++)); do
		t=""
		if ((vgstate == 0 && ours == 0)); then t=$(our_mount_targets | head -n 1); fi
		if [[ -z $t ]] && mountpoint -q -- "$MNT" 2>/dev/null; then t=$MNT; fi
		[[ -n $t ]] || break
		info "unmounting $t"
		umount -- "$t" || {
			warn "could not unmount $t; something is probably using it (a shell with it as its current directory, say). Nothing was removed."
			return 1
		}
	done
	if mountpoint -q -- "$MNT" 2>/dev/null; then
		warn "$MNT is still a mount point after eight unmounts; leaving it."
		return 1
	fi

	if ((vgstate == 2)); then
		warn "cannot ask LVM about $VG (no root, or no LVM); leaving it."
		return 1
	elif ((vgstate == 0)); then
		if ((ours == 0)); then
			info "removing volume group $VG"
			if ! vgremove --force --yes -- "$VG" >/dev/null 2>&1; then
				warn "could not remove volume group $VG (something is still using one of its volumes)."
				return 1
			fi
		else
			warn "a volume group named $VG exists but is not on this task's disk image ($IMG); leaving it, and leaving the image attached."
			return 1
		fi
	else
		# No group. A device-mapper node left behind by one (a learner who
		# removed the group while its volume was active) is removed by its exact
		# name, only for names that start with this task's group name.
		for dev in /dev/mapper/"$VG"-*; do
			[[ -e $dev ]] || continue
			name=${dev##*/}
			info "removing the leftover device-mapper device $name"
			dmsetup remove --retry -- "$name" >/dev/null 2>&1 || {
				warn "could not remove the device-mapper device $name"
				rc=1
			}
		done
	fi

	if [[ -e $IMG ]]; then
		for dev in $(loop_device_for "$IMG" || true); do
			info "detaching $dev"
			losetup --detach "$dev" || {
				warn "could not detach $dev"
				rc=1
			}
		done
	fi
	return "$rc"
}
