#!/usr/bin/env bash
#
# LLWL lab 3 -- teardown
#
#     sudo ./teardown.sh
#
# Removes everything the lab owns and leaves the machine as it was.
#
# This is the most dangerous script in the course, for a reason labs 1 and 2
# do not share: loop devices, device-mapper and LVM are global to the Mac.
# OrbStack machines share the host kernel, and that state survives `orb delete`.
# A vgremove acting on a hand-edited or corrupted manifest would reach past the
# machine this lab runs in. So:
#
#   * The manifest is a file on disk, so it is input, not authority. Every kind
#     of entry it can name is checked against lists written into this script
#     before anything is acted on. "vg rootvg", "loop /dev/loop7", "path /etc"
#     and "user root" each get a refusal by name, not a deletion.
#   * The volume group is never taken from the manifest at all. setup.sh does
#     not create it (the learner does), so there is no claim to read. It is
#     removed only if its NAME is on ALLOWED_VGS and its physical volumes sit on
#     a loop device backed by the lab's own image: two independent gates, the
#     second asking the system rather than a note.
#   * Loop devices are found by their backing file, which must be on
#     ALLOWED_LOOP_BACKING. This script never runs `losetup -D`.
#   * Nothing is deleted through a mount. A lab mountpoint is unmounted only if
#     its filesystem is a volume of the lab's group, and a path with a mount
#     anywhere beneath it is left alone.
#
# The learner's mount units are named from their mountpoints, which are fixed,
# so their names are fixed: they are listed below as literal names, not found by
# matching llwl* in /etc/systemd/system. systemd refuses to load a mount unit
# whose name is not the escaped form of its Where= path, so a mount unit for
# the lab's mountpoints cannot carry any other name.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

LAB_STATE=/var/lib/llwl-labs
MANIFEST=$LAB_STATE/lab3.manifest

IMAGE=/var/lib/llwl-storage.img
LAB_ROOT=/srv/llwl-storage
MOUNTPOINTS=("$LAB_ROOT/alpha" "$LAB_ROOT/beta")
UNIT_DIR=/etc/systemd/system

# The only things this script is ever allowed to touch. Exact names, not
# patterns.
ALLOWED=(
	"$IMAGE"
	"$LAB_ROOT"
	"$UNIT_DIR/llwl-collector.service"
	"$UNIT_DIR/llwl-nightly-cleanup.service"
)
ALLOWED_UNITS=(llwl-collector.service llwl-nightly-cleanup.service)
# systemd-escape --path --suffix=mount of each entry in MOUNTPOINTS.
ALLOWED_MOUNT_UNITS=('srv-llwl\x2dstorage-alpha.mount' 'srv-llwl\x2dstorage-beta.mount')
ALLOWED_USERS=(llwlcollect)
ALLOWED_VGS=(llwlvg)
ALLOWED_LOOP_BACKING=("$IMAGE")

need_linux
need_root
need_cmd systemctl

# Exact-match membership: in_list VALUE ITEM...
in_list() {
	local needle=$1 item
	shift
	for item in "$@"; do
		[[ $item == "$needle" ]] && return 0
	done
	return 1
}

# A path is deletable only if it is EXACTLY one of ALLOWED. Not a prefix match:
# a path below the lab root can lie on a filesystem the learner mounted on alpha
# or beta, and --one-file-system does not protect a path that is named
# explicitly. The lab root is removed as a whole, once, and has_mount_at_or_below
# refuses that if anything is mounted in it. The parent directory must not be a
# symlink; the last component may be one (a masked unit), and removing it
# removes the link.
is_allowed() {
	local p=$1 parent
	[[ $p == /* && $p != *..* ]] || return 1
	in_list "$p" "${ALLOWED[@]}" || return 1
	parent=$(dirname -- "$p")
	[[ $(readlink -f -- "$parent") == "$parent" ]]
}

# Is anything mounted at P or below it?
has_mount_at_or_below() {
	local p=$1 t
	while read -r t; do
		[[ $t == "$p" || $t == "$p"/* ]] && return 0
	done < <(findmnt --raw --noheadings --output TARGET 2>/dev/null)
	return 1
}

# The backing file of a loop device, or nothing.
backing_of() {
	# A device that does not exist is not an error here: it has no backing file.
	{ losetup --noheadings --output BACK-FILE -- "$1" 2>/dev/null || true; } | sed 's/^ *//; s/ *$//'
}

VG=${ALLOWED_VGS[0]}

# Anything this script was asked to do and could not. The manifest is kept if
# there is any, so a second run still knows what the lab owns.
failures=0
fail_step() {
	warn "$1"
	failures=$((failures + 1))
}

# Anything it was asked to touch and declined to. Refusing and carrying on is
# right, but the machine is then not in the state teardown promises, so each
# refusal is remembered and named again in the closing line, which says so and
# exits non-zero.
refused=()
refuse() {
	warn "$1"
	refused+=("${1#refusing to }")
}

# Only a unit that is actually enabled has anything to disable. A static unit
# answers is-enabled with success too, and `systemctl disable` on it fails.
disable_if_enabled() {
	local state
	state=$(systemctl is-enabled "$1" 2>/dev/null || true)
	case $state in
	enabled | enabled-runtime)
		info "disabling $1"
		systemctl disable "$1" >/dev/null || fail_step "could not disable $1"
		;;
	esac
}

units=() paths=() users=()

if [[ -f $MANIFEST ]]; then
	while read -r kind value; do
		[[ -z ${kind:-} || $kind == '#'* ]] && continue
		case $kind in
		unit) units+=("$value") ;;
		path) paths+=("$value") ;;
		user) users+=("$value") ;;
		# setup.sh writes none of these; the lab never creates them. A line
		# that names one was written by hand, so it is only ever refused or
		# acknowledged, never acted on: what gets removed is decided below,
		# from the allow-lists.
		vg)
			if in_list "$value" "${ALLOWED_VGS[@]}"; then
				info "manifest names volume group $value -- it is removed only if its physical volumes are on $IMAGE"
			else
				refuse "refusing to remove volume group $value -- not on this lab's allow-list"
			fi
			;;
		loop)
			back=$(backing_of "$value")
			if [[ -n $back ]] && in_list "$back" "${ALLOWED_LOOP_BACKING[@]}"; then
				info "manifest names loop device $value -- detached with the lab's others, by backing file"
			else
				refuse "refusing to detach loop device $value -- its backing file (${back:-none found}) is not on this lab's allow-list"
			fi
			;;
		mount)
			if in_list "$value" "${MOUNTPOINTS[@]}"; then
				info "manifest names mountpoint $value -- unmounted only if it holds a volume of $VG"
			else
				refuse "refusing to unmount $value -- not on this lab's allow-list"
			fi
			;;
		note) ;;
		*) warn "ignoring unknown manifest entry: $kind $value" ;;
		esac
	done <"$MANIFEST"
else
	warn "no manifest at $MANIFEST -- falling back to the default lab 3 layout"
	units=("${ALLOWED_UNITS[@]}")
	paths=("${ALLOWED[@]}")
	# The service account is recorded only when setup.sh created it, because
	# an account that was somebody else's first must survive. With no manifest
	# there is no record, so it is not deleted on a guess.
	if getent passwd "${ALLOWED_USERS[0]}" >/dev/null; then
		warn "NOTE: account ${ALLOWED_USERS[0]} left in place. With no manifest there is no record that this lab created it. If it is the lab's: sudo userdel ${ALLOWED_USERS[0]}"
	fi
fi

# ---------------------------------------------------------------------------
# 0. /etc/fstab. Teardown removes the logical volumes and the loop device. A
#    line there that names them (the group, the lab's mountpoints or its image)
#    would then point at a device that is gone, and without `nofail` that
#    stops the machine booting -- the one failure this lab is written to
#    prevent. /etc/fstab is a shared system file this lab did not create, so
#    it is never edited here: such a line is a refusal, raised BEFORE anything
#    is changed, and the operator fixes it and runs this again. Any matching
#    line refuses, nofail or not. (A line naming the volumes by UUID has the
#    lab's mountpoint in it too.)
# ---------------------------------------------------------------------------

fstab_pattern='llwlvg|/srv/llwl-storage|/var/lib/llwl-storage\.img'
stranding=()
if [[ -r /etc/fstab ]]; then
	while IFS= read -r line || [[ -n $line ]]; do
		[[ $line =~ ^[[:space:]]*(#|$) ]] && continue
		[[ $line =~ $fstab_pattern ]] && stranding+=("$line")
	done </etc/fstab
fi
if ((${#stranding[@]} > 0)); then
	for line in "${stranding[@]}"; do
		refuse "refusing to remove the lab's volumes while /etc/fstab still has this line: $line"
	done
	warn ""
	warn "Nothing was removed. Taking the volumes away while those lines stand can stop the machine booting: a missing device drops it into emergency mode. This script does not edit /etc/fstab. Remove the line(s), then run teardown.sh again."
	warn "Declined:"
	for r in "${refused[@]}"; do warn "  - $r"; done
	exit 1
fi

# ---------------------------------------------------------------------------
# 1. Units first: a running collector holds the log open on alpha, and a busy
#    filesystem cannot be unmounted.
# ---------------------------------------------------------------------------

for u in "${units[@]}"; do
	if ! in_list "$u" "${ALLOWED_UNITS[@]}"; then
		refuse "refusing to stop unit $u -- not on this lab's allow-list"
		continue
	fi
	systemctl is-active --quiet "$u" 2>/dev/null && { info "stopping $u"; systemctl stop "$u"; }
	disable_if_enabled "$u"
done

# ---------------------------------------------------------------------------
# 2. Lab mountpoints. A mountpoint is the lab's to unmount only if what is
#    mounted there is a volume of its group (mapper form: see fs_of). Anything
#    else is somebody else's mount: left, and the units and paths that would
#    pull it out from under them are left too.
#
#    Plain umount, never lazy: a busy mount is reported, not detached behind
#    the learner's back, and everything that depends on it is then skipped.
# ---------------------------------------------------------------------------

mount_units_safe=yes
for m in "${MOUNTPOINTS[@]}"; do
	is_mountpoint "$m" || continue
	src=$(fs_of "$m" || true)
	# Device-mapper doubles every hyphen in a name, so a group called llwlvg-x
	# shows up as /dev/mapper/llwlvg--x-<lv>, which the first glob alone would
	# take for one of ours. An LV name cannot begin with a hyphen, so the
	# doubled form is never one of this group's volumes.
	if [[ $src != /dev/mapper/$VG-* || $src == /dev/mapper/$VG--* ]]; then
		refuse "refusing to unmount $m -- what is mounted there (${src:-unknown}) is not a volume of $VG"
		mount_units_safe=no
		continue
	fi
	# The learner's mount unit, if there is one, is what mounted it: stop it
	# so systemd's idea of the state matches.
	for mu in "${ALLOWED_MOUNT_UNITS[@]}"; do
		[[ $(systemd-escape --path --suffix=mount -- "$m") == "$mu" ]] || continue
		systemctl is-active --quiet "$mu" 2>/dev/null && { info "stopping $mu"; systemctl stop "$mu" || true; }
	done
	if is_mountpoint "$m"; then
		info "unmounting $m"
		umount -- "$m" || fail_step "could not unmount $m (something is using it?) -- check with: sudo fuser -vm $m"
	fi
done

# ---------------------------------------------------------------------------
# 3. The learner's mount units. Exact names from ALLOWED_MOUNT_UNITS, in
#    /etc/systemd/system only, and only if no lab mountpoint was found holding
#    somebody else's filesystem.
# ---------------------------------------------------------------------------

if [[ $mount_units_safe == yes ]]; then
	for mu in "${ALLOWED_MOUNT_UNITS[@]}"; do
		disable_if_enabled "$mu"
		for f in "$UNIT_DIR/$mu" "$UNIT_DIR/$mu.d"; do
			if [[ -e $f || -L $f ]]; then
				info "removing $f"
				rm -rf --one-file-system -- "$f"
			fi
		done
	done
else
	warn "left the lab's mount units in place -- a lab mountpoint holds a filesystem that is not this lab's"
fi
systemctl daemon-reload
for u in "${ALLOWED_UNITS[@]}" "${ALLOWED_MOUNT_UNITS[@]}"; do systemctl reset-failed "$u" 2>/dev/null || true; done

# ---------------------------------------------------------------------------
# 4. LVM. vg_exists is three-valued: 2 is "could not look", not "not there".
#    The PV list is read BEFORE the group is removed, because afterwards there
#    is no group to ask, and each PV was already proved to sit on our image.
# ---------------------------------------------------------------------------

# Set only when the group is gone. Detaching a loop device that device-mapper
# still holds does not fail -- losetup sets autoclear and returns 0 -- so the
# PV would vanish from under a live group, vg_is_ours could then never find it
# on our image again, and a re-run would refuse its own group for good. Step 5
# therefore needs this, not merely the absence of an error.
vg_gone=no
vg_state=0
vg_exists "$VG" || vg_state=$?
[[ $vg_state == 1 ]] && vg_gone=yes
case $vg_state in
0)
	# vg_is_ours is three-valued too: 1 is "not ours", 2 is "could not look".
	ours_state=0
	vg_is_ours "$VG" "$IMAGE" || ours_state=$?
	if ! in_list "$VG" "${ALLOWED_VGS[@]}"; then
		refuse "refusing to remove volume group $VG -- not on this lab's allow-list"
	elif ((ours_state == 2)); then
		fail_step "cannot tell whether volume group $VG is this lab's; run teardown.sh as root -- left in place"
	elif ((ours_state != 0)); then
		refuse "refusing to remove volume group $VG -- its physical volumes are not all on $IMAGE, so it is not this lab's"
	else
		pvs_to_remove=()
		while read -r pv; do
			[[ -n $pv ]] && pvs_to_remove+=("$pv")
		done < <(pvs --noheadings -o pv_name --select "vg_name=$VG" | tr -d ' ')
		# A mounted volume cannot be removed, so one the learner mounted
		# somewhere else is reported by lvremove failing, not forced.
		if lvremove --yes -- "$VG" && vgremove --yes -- "$VG"; then
			info "removed volume group $VG"
			vg_gone=yes
			for pv in "${pvs_to_remove[@]}"; do
				pvremove --yes -- "$pv" >/dev/null 2>&1 || warn "could not wipe the LVM label on $pv"
			done
		else
			fail_step "could not remove volume group $VG (is one of its volumes still mounted?) -- left in place"
		fi
	fi
	;;
2) fail_step "cannot ask LVM whether $VG exists; run teardown.sh as root" ;;
esac

# ---------------------------------------------------------------------------
# 5. Loop devices, found by backing file. Never losetup -D.
# ---------------------------------------------------------------------------

for img in "${ALLOWED_LOOP_BACKING[@]}"; do
	devs=$(loop_device_for "$img" 2>/dev/null || true)
	if [[ $vg_gone != yes && -n $devs ]]; then
		fail_step "not detaching the loop device(s) for $img ($(tr '\n' ' ' <<<"$devs")) -- volume group $VG is still there and may have physical volumes on them"
		continue
	fi
	for dev in $devs; do
		# Defence against the lookup itself being wrong: ask the device.
		back=$(backing_of "$dev")
		if ! in_list "$back" "${ALLOWED_LOOP_BACKING[@]}"; then
			refuse "refusing to detach $dev -- its backing file ($back) is not on this lab's allow-list"
			continue
		fi
		info "detaching $dev"
		losetup --detach "$dev" || fail_step "could not detach $dev (still in use?) -- left in place"
	done
done

# ---------------------------------------------------------------------------
# 6. Paths, in reverse order, allow-list checked. Never through a mount, and
#    never the image while a loop device still holds it.
# ---------------------------------------------------------------------------

for ((i = ${#paths[@]} - 1; i >= 0; i--)); do
	p=${paths[i]}
	if ! is_allowed "$p"; then
		refuse "refusing to delete $p -- not on this lab's allow-list"
		continue
	fi
	[[ -e $p || -L $p ]] || continue
	if has_mount_at_or_below "$p"; then
		fail_step "not deleting $p -- a filesystem is mounted at or below it"
		continue
	fi
	if in_list "$p" "${ALLOWED_LOOP_BACKING[@]}" && loop_device_for "$p" >/dev/null 2>&1; then
		fail_step "not deleting $p -- a loop device is still attached to it"
		continue
	fi
	info "removing $p"
	rm -rf --one-file-system -- "$p"
done

systemctl daemon-reload

# ---------------------------------------------------------------------------
# 7. The account. Name checked against the allow-list. No --remove: it has no
#    home directory, and a home path is not something to take from a file.
# ---------------------------------------------------------------------------

for u in "${users[@]}"; do
	if ! in_list "$u" "${ALLOWED_USERS[@]}"; then
		refuse "refusing to delete user $u -- not on this lab's allow-list"
		continue
	fi
	getent passwd "$u" >/dev/null || continue
	info "deleting user $u"
	delete_user_keep_home "$u" || fail_step "$u is still there; remove it by hand once its processes are gone"
done

# ---------------------------------------------------------------------------
# 8. Lab bookkeeping. The manifest stays if something above could not be done,
#    so that running this again knows what is still the lab's.
# ---------------------------------------------------------------------------

if ((failures > 0)); then
	warn "$failures step(s) did not finish; the manifest is kept. Fix the cause and run teardown.sh again."
	exit 1
fi
rm -f "$MANIFEST"
[[ -d $LAB_STATE ]] && rmdir --ignore-fail-on-non-empty "$LAB_STATE"

# Refusals do not keep the manifest -- everything the lab owned is gone -- but
# they do mean this is not the clean machine the script promises, so it says
# what was left and why, and does not claim to be done.
if ((${#refused[@]} > 0)); then
	warn ""
	warn "Lab 3 removed everything it owns, but declined ${#refused[@]} request(s) and left what they named exactly as it was:"
	for r in "${refused[@]}"; do warn "  - $r"; done
	warn "Each is something this lab does not own. If one of them is yours to remove, do it by hand; this script will not."
	exit 1
fi

cat <<'DONE'

Lab 3 removed.

  Verify nothing else survived:

      sudo vgs; sudo losetup --list; sudo dmsetup ls
      ls -d /srv/llwl-storage /var/lib/llwl-storage.img 2>/dev/null
      ls /etc/systemd/system | grep llwl
      getent passwd llwlcollect

Re-plant any time with: sudo ./setup.sh

DONE
