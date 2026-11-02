#!/usr/bin/env bash
#
# LLWL lab 3 -- checker
#
#     ./check.sh        all four tiers
#     ./check.sh 3      just tier 3
#
# Run this as YOURSELF, not with sudo. It asks for sudo once, because LVM will
# not answer questions from anybody else.
#
# Tier 4 is the point of the lab, and it is a conjunction: nothing deleted is
# still held open, the volume group still has room in it, and the collector is
# still running and writing. Each half closes a shortcut that makes the
# symptom go away without fixing anything.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

VG=llwlvg
IMAGE=/var/lib/llwl-storage.img
LAB_ROOT=/srv/llwl-storage
ALPHA=$LAB_ROOT/alpha
BETA=$LAB_ROOT/beta
COLLECT_USER=llwlcollect
COLLECT_SVC=llwl-collector.service
LOG=$ALPHA/collector.log

need_linux
need_cmd systemctl
refuse_root

TIER=${1:-all}
case $TIER in
1 | 2 | 3 | 4 | all) ;;
*) die "usage: $0 [1|2|3|4]" ;;
esac
want_tier() { [[ $TIER == all || $TIER == "$1" ]]; }

if ! sudo -n true 2>/dev/null; then
	info "This checker has to ask LVM and systemd questions that need root, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

# ---------------------------------------------------------------------------
# Standing safety checks -- every run, before any tier
# ---------------------------------------------------------------------------

section "Safety"

# A mount line without nofail drops the machine into emergency mode at boot the
# day the device is not there.
bad=$(fstab_lines_missing_nofail "$LAB_ROOT|$VG" || true)
if [[ -n $bad ]]; then
	fail "/etc/fstab has a line for this lab without nofail: $bad -- a missing device would stop the machine booting"
else
	pass "no /etc/fstab line for this lab lacks nofail"
fi

# findmnt --verify complains about the whole machine. Only what mentions this
# lab is the learner's problem.
verify=$(findmnt --verify 2>&1 || true)
mine=$(grep -iE "llwl|$LAB_ROOT" <<<"$verify" | grep -iE 'error|warning|unreachable|not found|unknown' || true)
if [[ -n $mine ]]; then
	fail "findmnt --verify reports a problem with this lab's mounts: $(head -n1 <<<"$mine")"
else
	pass "findmnt --verify has nothing to say about this lab"
fi
others=$(grep -viE "llwl|$LAB_ROOT" <<<"$verify" | grep -iE '\[(E|W)\]|error|warning' || true)
if [[ -n $others ]]; then
	note "findmnt --verify also reports problems unrelated to this lab; they do not affect the verdict"
fi

# Without the LVM tools every vgs below would exit 127, which the harness reads
# as a crashed lab.
if ! have_lvm; then
	missing=''
	command -v vgs >/dev/null 2>&1 || missing+=' lvm2'
	command -v parted >/dev/null 2>&1 || missing+=' parted'
	command -v lsof >/dev/null 2>&1 || missing+=' lsof'
	fail "the LVM tools are not installed; missing packages:${missing:- lvm2}"
	finish || true
	exit 1
fi

# ---------------------------------------------------------------------------
# Tier 1 -- the tools
# ---------------------------------------------------------------------------

if want_tier 1; then
	section "Tier 1 -- the tools"
	for pair in lvm2:vgs parted:parted lsof:lsof; do
		if command -v "${pair#*:}" >/dev/null 2>&1; then
			pass "${pair%%:*} is installed"
		else
			fail "${pair%%:*} is not installed"
		fi
	done
fi

# Free extents as a number. State 2 is "could not look", which is not 0.
free_state=0
free_extents=$(vg_free_extents "$VG") || free_state=$?

# ---------------------------------------------------------------------------
# Tier 2 -- the stack
# ---------------------------------------------------------------------------

if want_tier 2; then
	section "Tier 2 -- the volume group"

	vg_state=0
	vg_exists "$VG" || vg_state=$?
	if ((vg_state == 2)); then
		fail "could not ask LVM whether $VG exists (no sudo ticket)"
	elif ((vg_state != 0)); then
		fail "there is no volume group called $VG"
	else
		pass "volume group $VG exists"
		npv=$(sudo -n pvs --noheadings -o pv_name --select "vg_name=$VG" 2>/dev/null | grep -c . || true)
		if [[ $npv == 2 ]]; then
			pass "$VG spans two physical volumes"
		else
			fail "$VG has $npv physical volumes, and it should have two"
		fi
		own=0
		vg_is_ours "$VG" "$IMAGE" || own=$?
		if ((own == 0)); then
			pass "$VG lives on $IMAGE"
		else
			fail "$VG does not live on $IMAGE"
		fi
	fi

	for lv in alpha beta; do
		lv_state=0
		lv_exists "$VG" "$lv" || lv_state=$?
		if ((lv_state == 2)); then
			fail "could not ask LVM whether $lv exists (no sudo ticket)"
			continue
		elif ((lv_state != 0)); then
			fail "there is no logical volume $VG/$lv"
			continue
		fi
		pass "logical volume $VG/$lv exists"
		fstype=$(sudo -n blkid -o value -s TYPE "/dev/$VG/$lv" 2>/dev/null || true)
		if [[ $fstype == ext4 ]]; then
			pass "$lv holds an ext4 filesystem"
		else
			fail "$lv holds ${fstype:-no filesystem}, not ext4"
		fi
	done

	if ((free_state == 2)); then
		fail "could not ask LVM how much room $VG has left (no sudo ticket)"
	elif ((free_extents > 0)); then
		pass "$VG still has $free_extents free extents"
	else
		fail "$VG has no free extents left; a volume group with no room cannot grow a volume later"
	fi
fi

# ---------------------------------------------------------------------------
# Tier 3 -- mounted, and usable by the service
# ---------------------------------------------------------------------------

if want_tier 3; then
	section "Tier 3 -- mounts and ownership"

	for dir in "$ALPHA" "$BETA"; do
		unit=$(systemd-escape --path --suffix=mount "$dir")
		if is_mountpoint "$dir"; then
			pass "$dir is mounted"
		else
			fail "nothing is mounted on $dir"
		fi
		if [[ $(systemctl is-enabled "$unit" 2>/dev/null || true) == enabled ]]; then
			pass "$unit is enabled"
		else
			fail "$unit is not an enabled mount unit"
		fi
		out=$(sudo -n systemd-analyze verify "$unit" 2>&1 || true)
		if [[ -z $out ]]; then
			pass "systemd-analyze verify is clean on $unit"
		else
			fail "systemd-analyze verify complains about $unit: $(head -n1 <<<"$out")"
		fi
	done

	# Ask whether the account can write, not who owns the directory.
	probe=$ALPHA/.llwl-probe-$$
	if sudo -n -u "$COLLECT_USER" touch -- "$probe" 2>/dev/null; then
		pass "$COLLECT_USER can write to $ALPHA"
		sudo -n rm -f -- "$probe"
	else
		fail "$COLLECT_USER cannot write to $ALPHA"
	fi
fi

# ---------------------------------------------------------------------------
# Tier 4 -- the defect
# ---------------------------------------------------------------------------

if want_tier 4; then
	section "Tier 4 -- where did the space go?"

	for dir in "$ALPHA" "$BETA"; do
		held_state=0
		held=$(deleted_files_held_open "$dir") || held_state=$?
		if ((held_state == 2)); then
			fail "could not look for deleted files held open under $dir (no sudo ticket)"
		elif ((held_state == 0)); then
			fail "a deleted file is still held open under $dir: $(head -n1 <<<"$held")"
		else
			pass "no deleted file is held open under $dir"
		fi
	done

	if ((free_state == 2)); then
		fail "could not ask LVM how much room $VG has left (no sudo ticket)"
	elif ((free_extents > 0)); then
		pass "$VG still has free extents"
	else
		fail "$VG has no free extents left. Growing the volume (lvextend --resizefs) makes df look healthy, but it fixes nothing: the deleted log is still held open and still growing, and the space it takes is now space you cannot get back. The room in the volume group is what you keep for the next real problem."
	fi

	if systemctl is-active --quiet "$COLLECT_SVC"; then
		pass "$COLLECT_SVC is running"
		pid=$(systemctl show --property=MainPID --value "$COLLECT_SVC")
		writing=no
		if [[ -s $LOG ]] && [[ $pid =~ ^[0-9]+$ ]] && ((pid > 0)); then
			for fd in $(sudo -n find "/proc/$pid/fd" -maxdepth 1 -type l 2>/dev/null); do
				[[ $(sudo -n readlink -- "$fd" 2>/dev/null || true) == "$LOG" ]] && writing=yes
			done
		fi
		if [[ $writing == yes ]]; then
			pass "the collector has $LOG open and it is there"
		else
			fail "the collector is running but is not writing to a log you can see at $LOG"
		fi
	else
		fail "$COLLECT_SVC is not running; stopping the collector makes df look healthy because nothing is writing"
	fi
fi

if finish; then exit 0; else exit 1; fi
