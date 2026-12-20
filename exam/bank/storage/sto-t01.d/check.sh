#!/usr/bin/env bash
#
# Exam task sto-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural, and read-only: it never mounts anything and never writes to
# /etc/fstab. The question is how a boot would treat the entry, and systemd
# answers that itself: its fstab generator, run on the real file into a scratch
# directory, makes the mount unit and says whether local-fs.target "requires"
# it (a missing disk stops the boot) or only "wants" it (the boot carries on).
# findmnt --verify is NOT used for that: util-linux 2.39 still reports a missing
# source as an error on a nofail line, so it cannot tell the two apart. It is
# used only to see that the entry still parses.
#
# The entry must stay as it was apart from the options: same disk, same mount
# point, same type, still mounted at boot when the disk is present (so noauto is
# not an answer), and still a disk that is not here (so making one appear is
# not an answer). nofail itself is required: x-systemd.automount keeps a boot
# from stopping too, but it is a different design, and the line has to say what
# the question asks for.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

FSTAB=/etc/fstab
GENERATOR=/usr/lib/systemd/system-generators/systemd-fstab-generator

need_linux
need_cmd findmnt
refuse_root

section "the /etc/fstab entry for $MNT"

# --- is the entry still there, and still the same disk -----------------------

entries=$(fstab_live_entries "$FSTAB")
count=0
[[ -z $entries ]] || count=$(wc -l <<<"$entries" | tr -d ' ')
if ((count == 0)); then
	fail "$FSTAB has no entry for $MNT any more (removed, or commented out)"
	finish || exit 1
elif ((count > 1)); then
	fail "$FSTAB lists $MNT $count times"
	finish || exit 1
fi
read -ra f <<<"$entries"
if [[ ${f[0]} == "$DEVSPEC" && ${f[2]:-} == "$FSTYPE" ]]; then
	pass "the entry is still for $DEVSPEC, type $FSTYPE, at $MNT"
else
	fail "the entry is for ${f[0]}, type ${f[2]:-none}: it has to stay $DEVSPEC, type $FSTYPE"
fi
if [[ -e /dev/disk/by-uuid/$UUID ]]; then
	fail "a disk with UUID $UUID exists now; the entry is meant to be for a disk that is not installed yet"
else
	pass "the disk is still not on the machine"
fi

# --- the option the question is about ----------------------------------------

if missing=$(fstab_lines_missing_nofail "[[:space:]]$MNT([[:space:]]|\$)" "$FSTAB"); then
	fail "the entry has no nofail option: $missing"
else
	pass "the entry has the nofail option"
fi

# --- how a boot would treat it ------------------------------------------------

if [[ -x $GENERATOR ]] && command -v systemd-escape >/dev/null 2>&1; then
	scratch=$(mktemp -d)
	trap 'rm -rf -- "$scratch"' EXIT
	mkdir -- "$scratch/normal" "$scratch/early" "$scratch/late"
	unit=$(systemd-escape --path --suffix=mount "$MNT")
	# With x-systemd.automount the boot wires up the automount unit instead.
	automount=${unit%.mount}.automount
	# A fixed command line, so that what the machine booted with does not matter.
	SYSTEMD_FSTAB=$FSTAB SYSTEMD_PROC_CMDLINE="root=/dev/null ro" SYSTEMD_LOG_LEVEL=err \
		"$GENERATOR" "$scratch/normal" "$scratch/early" "$scratch/late" >/dev/null 2>&1 || true
	if [[ -e $scratch/normal/local-fs.target.requires/$unit || -e $scratch/normal/local-fs.target.requires/$automount ]]; then
		fail "a boot would treat $MNT as required: with its disk missing it would stop in emergency mode"
	elif [[ -e $scratch/normal/local-fs.target.wants/$unit || -e $scratch/normal/local-fs.target.wants/$automount ]]; then
		pass "a boot would carry on without $MNT if its disk is missing, and mount it if the disk is there"
	else
		fail "a boot would not mount $MNT at all, whether or not its disk is there"
	fi
else
	skip "systemd's fstab generator is not available here; the nofail test above is all there is"
fi

# --- does it parse -------------------------------------------------------------

lineno=$(grep -n -F -- "$entries" "$FSTAB" | head -n 1 | cut -d: -f1 || true)
verify=$(findmnt --verify --tab-file "$FSTAB" 2>&1 || true)
if [[ -n $lineno ]] && grep -q "parse error at line $lineno " <<<"$verify"; then
	fail "findmnt cannot parse the entry (line $lineno of $FSTAB)"
else
	pass "findmnt can parse the entry"
fi

finish
