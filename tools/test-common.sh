#!/usr/bin/env bash
#
# tools/test-common.sh -- unit tests for exercises/lib/common.sh.
#
#     orb -m llwl-test -u root /tmp/llwl/tools/test-common.sh
#
# Runs as root because it creates throwaway accounts. It removes them again.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../exercises/lib/common.sh
source "$HERE/../exercises/lib/common.sh"

U=llwltmpa
V=llwltmpb
D=/tmp/llwl-probe-dir

# Storage state the tests below build. Loop devices, volume groups and device-
# mapper nodes belong to the HOST kernel, not to this machine -- they survive
# `orb delete` and show up on the Mac -- so everything here is named, found by
# that name, and reaped on every exit path, including a run that died halfway.
IMG=/tmp/llwl-probe.img
IMG2=/tmp/llwl-probe-other.img
MNT=/tmp/llwl-probe-mnt
HOLDER=llwl-probe-holder
TVG=llwlprobevg
TLV=llwlprobelv
SHADOW_PATH=/tmp/llwl-probe-path
STUBS=/tmp/llwl-probe-stubs
ERRF=/tmp/llwl-probe-err
SUDOERS=/etc/sudoers.d/llwl-probe-tmp
storage_cleanup() {
	local dev img
	systemctl stop "$HOLDER.service" 2>/dev/null || true
	systemctl reset-failed "$HOLDER.service" 2>/dev/null || true
	umount -R "$MNT" 2>/dev/null || true
	if command -v vgs >/dev/null 2>&1; then
		vgchange -an "$TVG" >/dev/null 2>&1 || true
		lvremove -qff "$TVG" >/dev/null 2>&1 || true
		vgremove -qff "$TVG" >/dev/null 2>&1 || true
	fi
	for img in "$IMG" "$IMG2"; do
		[[ -e $img ]] || continue
		while read -r dev; do
			[[ -n $dev ]] || continue
			pvremove -qff -y "$dev" >/dev/null 2>&1 || true
			losetup -d "$dev" 2>/dev/null || true
		done < <(losetup --noheadings -O NAME -j "$img" 2>/dev/null)
	done
	rm -f "$IMG" "$IMG2"
	rm -rf "$MNT" "$SHADOW_PATH" "$STUBS"
	rm -f "$SUDOERS" "$ERRF"
	return 0
}

cleanup() {
	storage_cleanup
	delete_user "$U" || true
	delete_user "$V" || true
	groupdel llwltmpg 2>/dev/null || true
	rm -rf "$D"
}
trap cleanup EXIT
cleanup

groupadd llwltmpg
useradd --create-home --shell /bin/bash --groups llwltmpg "$U"
useradd --create-home --shell /usr/sbin/nologin "$V"
mkdir -p "$D"

# 127 is "no such command", which for these tests means the helper is not
# there at all -- a renamed or deleted function. To `no()` that looks exactly
# like a probe answering "no", so a whole file of tests would go green over a
# library that no longer exists. Tell the two apart and fail loudly.
ok() {
	local rc=0
	"$@" || rc=$?
	if ((rc == 127)); then
		fail "$* -- no such helper (exit 127); the function is missing, not answering"
	elif ((rc == 0)); then
		pass "$*"
	else
		fail "$*"
	fi
}
no() {
	local rc=0
	"$@" || rc=$?
	if ((rc == 127)); then
		fail "NOT $* -- no such helper (exit 127); the function is missing, not answering"
	elif ((rc == 0)); then
		fail "NOT $*"
	else
		pass "NOT $*"
	fi
}

section "existence"
ok user_exists "$U"
no user_exists llwlnosuchuser

# Review Focus 3: every probe must be false-and-quiet for a missing account,
# never a sudo error and never a set -e kill.
section "a user that does not exist is simply 'cannot', not an error"
no can_user_read llwlnosuchuser /etc/hostname
no can_user_write llwlnosuchuser /tmp
no can_user_create llwlnosuchuser /tmp
no can_user_login llwlnosuchuser
no can_user_traverse llwlnosuchuser /tmp
stderr=$(can_user_read llwlnosuchuser /etc/hostname 2>&1 >/dev/null || true)
if [[ -z $stderr ]]; then pass "no stderr noise for a missing user"; else fail "leaked to stderr: $stderr"; fi

section "read, write, traverse, create"
chmod 0700 "$D"
chown "$U:$U" "$D"
ok can_user_create "$U" "$D"
no can_user_create "$V" "$D"
ok can_user_traverse "$U" "$D"
no can_user_traverse "$V" "$D"
printf 'x\n' >"$D/f"
chmod 0640 "$D/f"
chown "$U:llwltmpg" "$D/f"
ok can_user_read "$U" "$D/f"
ok can_user_write "$U" "$D/f"

section "setgid inheritance is observable"
chgrp llwltmpg "$D"
chmod 2770 "$D"
if [[ $(new_file_group "$U" "$D") == llwltmpg ]]; then
	pass "new_file_group sees the setgid group"
else
	fail "new_file_group returned $(new_file_group "$U" "$D"), expected llwltmpg"
fi

section "login"
ok can_user_login "$U"
no can_user_login "$V"          # nologin shell

# The spec flags this as unverified: does sudo's PAM account phase reject an
# expired account? If this test fails, can_user_login needs the account_expired
# fallback wired into it -- see Step 4.
usermod --expiredate 2020-01-01 "$U"
ok account_expired "$U"
no can_user_login "$U"

# The expiry date is the first day the account is disabled, so today counts as
# expired and tomorrow does not. Pins the boundary (checked against `su`).
today=$(($(date +%s) / 86400))
usermod --expiredate "$today" "$U"
ok account_expired "$U"
no can_user_login "$U"
usermod --expiredate $((today + 1)) "$U"
no account_expired "$U"
ok can_user_login "$U"

usermod --expiredate '' "$U"
no account_expired "$U"

section "uids are numbers"
if [[ $(uid_of "$U") -gt 0 ]]; then pass "uid_of returns a number"; else fail "uid_of"; fi
ok uid_has_name "$(uid_of "$U")"
no uid_has_name 61999

section "acl support detection"
if have_working_acls /tmp; then
	pass "have_working_acls says yes on /tmp"
	if [[ -n $(acl_of /tmp) ]]; then pass "acl_of prints something"; else fail "acl_of empty"; fi
else
	skip "no ACL support here -- tier 4 will skip, which is the point"
fi

# ---------------------------------------------------------------------------
# Storage probes. Same contract as the account probes: 1 for "no", quiet and
# safe when the thing is absent, callable inside `if`.
# ---------------------------------------------------------------------------

# is DESCRIPTION GOT WANT -- compare a probe's printed answer.
is() {
	if [[ $2 == "$3" ]]; then pass "$1"; else fail "$1 -- got '$2', want '$3'"; fi
}
# quietly CMD... -- run it for its exit status, discarding what it prints.
quietly() { "$@" >/dev/null; }
# as_u_probe CMD... -- run a common.sh function as the unprivileged $U, keeping
# its stdout, stderr and exit status apart in P_OUT, P_ERR and P_RC.
as_u_probe() {
	P_RC=0
	P_OUT=$(as_user "$U" "$BASH" -c "source '$HERE/../exercises/lib/common.sh'; \"\$@\"" _ "$@" 2>"$ERRF") || P_RC=$?
	P_ERR=$(<"$ERRF")
}
# cannot_look DESCRIPTION -- after as_u_probe: exactly "I could not look".
cannot_look() {
	if ((P_RC == 2)) && [[ -z $P_OUT && $P_ERR == *"cannot "* ]]; then
		pass "$1: rc 2, nothing on stdout, a warning on stderr"
	else
		fail "$1: rc=$P_RC stdout='$P_OUT' stderr='$P_ERR' (want rc 2, empty stdout, a warning)"
	fi
}
# silent CMD... -- the probe must say nothing on stderr, whatever it answers.
silent() {
	local err
	err=$("$@" 2>&1 >/dev/null || true)
	if [[ -z $err ]]; then pass "quiet: $*"; else fail "$* leaked to stderr: $err"; fi
}

# Several checks below assert that a probe prints NOTHING. A probe that does not
# exist prints nothing too, so pin that every one of them is a real function.
section "storage probes exist"
for probe in have_lvm vg_exists lv_exists vg_is_ours vg_free_extents loop_device_for is_mountpoint \
	fs_of deleted_files_held_open fstab_lines_missing_nofail; do
	if declare -F "$probe" >/dev/null; then pass "$probe is defined"; else fail "$probe is not defined"; fi
done

section "have_lvm"
# Not asserted false on a stock machine: lvm2 gets installed here later and
# that assertion would flip for a reason unrelated to the code. Shadow PATH.
mkdir -p "$SHADOW_PATH/none" "$SHADOW_PATH/vgs-only" "$SHADOW_PATH/both"
for t in vgs-only both; do printf '#!/bin/sh\nexit 0\n' >"$SHADOW_PATH/$t/vgs"; done
printf '#!/bin/sh\nexit 0\n' >"$SHADOW_PATH/both/lvs"
chmod +x "$SHADOW_PATH"/*/vgs "$SHADOW_PATH/both/lvs"
no env PATH="$SHADOW_PATH/none" "$BASH" -c "source '$HERE/../exercises/lib/common.sh'; have_lvm"
no env PATH="$SHADOW_PATH/vgs-only" "$BASH" -c "source '$HERE/../exercises/lib/common.sh'; have_lvm"
ok env PATH="$SHADOW_PATH/both" "$BASH" -c "source '$HERE/../exercises/lib/common.sh'; have_lvm"
if command -v vgs >/dev/null 2>&1 && command -v lvs >/dev/null 2>&1; then
	ok have_lvm
else
	skip "lvm2 is not installed here -- the real have_lvm and the VG tests below are skipped"
fi

# With no LVM tools at all, every LVM probe is a quiet no, and the free-extent
# count is still a number.
shadowed() { env PATH="$SHADOW_PATH/none" "$BASH" -c "source '$HERE/../exercises/lib/common.sh'; \"\$@\"" _ "$@"; }
no shadowed vg_exists "$TVG"
no shadowed lv_exists "$TVG" "$TLV"
silent shadowed vg_exists "$TVG"
silent shadowed lv_exists "$TVG" "$TLV"
is "vg_free_extents without LVM tools" "$(shadowed vg_free_extents "$TVG" || true)" 0
silent shadowed vg_free_extents "$TVG"

section "LVM probes for a volume group that does not exist"
no vg_exists "$TVG"
no lv_exists "$TVG" "$TLV"
silent vg_exists "$TVG"
silent lv_exists "$TVG" "$TLV"
is "vg_free_extents of a missing VG" "$(vg_free_extents "$TVG" || true)" 0
silent vg_free_extents "$TVG"
# A group that is genuinely absent is a clean 0 with status 0; "could not look"
# (below) is the other answer, and must differ from it.
ok quietly vg_free_extents "$TVG"

section "LVM probes cannot tell 'absent' from 'not allowed to look' -- they must say which"
if command -v vgs >/dev/null 2>&1 && command -v lvs >/dev/null 2>&1; then
	as_u_probe vg_exists "$TVG"
	cannot_look "vg_exists as an unprivileged user with no sudo ticket"
	as_u_probe lv_exists "$TVG" "$TLV"
	cannot_look "lv_exists as an unprivileged user with no sudo ticket"
	as_u_probe vg_free_extents "$TVG"
	cannot_look "vg_free_extents as an unprivileged user with no sudo ticket"
else
	skip "no lvm2 here -- the cannot-look LVM tests are skipped"
fi

section "is_mountpoint"
ok is_mountpoint /
no is_mountpoint /etc
no is_mountpoint /nonexistent/llwl
silent is_mountpoint /nonexistent/llwl

section "loop_device_for, fs_of and is_mountpoint against a real loop device"
truncate -s 128M "$IMG"
is "loop_device_for an unattached file prints nothing" "$(loop_device_for "$IMG" || true)" ""
no loop_device_for "$IMG"
no loop_device_for /nonexistent/llwl.img
silent loop_device_for /nonexistent/llwl.img
LOOP=$(losetup --find --show "$IMG")
is "loop_device_for finds the attached device" "$(loop_device_for "$IMG" || true)" "$LOOP"
ok quietly loop_device_for "$IMG"

mkfs.ext4 -q "$LOOP"
mkdir -p "$MNT"
mount "$LOOP" "$MNT"
ok is_mountpoint "$MNT"
mkdir "$MNT/sub"
no is_mountpoint "$MNT/sub"
is "fs_of the mountpoint" "$(fs_of "$MNT" || true)" "$LOOP"
is "fs_of a directory inside it" "$(fs_of "$MNT/sub" || true)" "$LOOP"
root_src=$(fs_of / || true)
if [[ -n $root_src && $root_src != "$LOOP" && $root_src != *'['* ]]; then
	pass "fs_of / is a bare device, not the loop mount ($root_src)"
else
	fail "fs_of / returned '$root_src'"
fi
is "fs_of a path that does not exist prints nothing" "$(fs_of /nonexistent/llwl || true)" ""
no fs_of /nonexistent/llwl
silent fs_of /nonexistent/llwl

section "deleted_files_held_open"
# One holder, five descriptors:
#   a  on the ext4 mount, deleted, opened twice  -> one line, not two
#   b  on the root filesystem, deleted           -> not on the mount
#   c  on a tmpfs mounted INSIDE the mount       -> a different filesystem, so not this mount's
#   d  on the ext4 mount, NOT deleted            -> not "deleted"
mkdir "$MNT/inner"
mount -t tmpfs tmpfs "$MNT/inner"
printf 'a\n' >"$MNT/a-held"
printf 'b\n' >"$D/b-held"
printf 'c\n' >"$MNT/inner/c-held"
printf 'd\n' >"$MNT/d-live"
no deleted_files_held_open "$MNT"
silent deleted_files_held_open "$MNT"
systemd-run --quiet --collect --unit="$HOLDER" \
	sh -c "exec 3<'$MNT/a-held' 4<'$D/b-held' 5<'$MNT/inner/c-held' 6<'$MNT/d-live' 7<'$MNT/a-held'; exec sleep 600"
holder_pid=$(systemctl show -p MainPID --value "$HOLDER.service")
for _ in {1..50}; do
	[[ -e /proc/$holder_pid/fd/7 ]] && break
	sleep 0.1
done
[[ -e /proc/$holder_pid/fd/7 ]] || fail "test setup: holder $holder_pid never opened its files"
rm -f "$MNT/a-held" "$D/b-held" "$MNT/inner/c-held"
is "held-open deleted file on the mount, once, as 'pid command path'" \
	"$(deleted_files_held_open "$MNT" || true)" "$holder_pid sleep $MNT/a-held"
ok quietly deleted_files_held_open "$MNT"
is "scoped to the nested mount only" \
	"$(deleted_files_held_open "$MNT/inner" || true)" "$holder_pid sleep $MNT/inner/c-held"
no deleted_files_held_open /nonexistent/llwl
silent deleted_files_held_open /nonexistent/llwl

# The probe has two other branches that a root-only suite never reaches.
# 1. Not root, no sudo ticket: it cannot see other processes' descriptors, and
#    "nothing is held open" would be a lie. rc 2, a warning, nothing on stdout.
as_u_probe deleted_files_held_open "$MNT"
cannot_look "deleted_files_held_open as an unprivileged user with no sudo ticket"
# 2. Not root, with sudo: the function body is shipped to a root shell with
#    declare -f, which is the riskiest quoting in the file. The drop-in is
#    removed again here and, should anything die first, by storage_cleanup.
printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$U" >"$SUDOERS"
chmod 0440 "$SUDOERS"
visudo -cqf "$SUDOERS" || fail "test setup: sudoers drop-in did not validate"
as_u_probe deleted_files_held_open "$MNT"
rm -f "$SUDOERS"
is "via sudo: same line as the root branch" "$P_OUT" "$holder_pid sleep $MNT/a-held"
is "via sudo: exit 0, quiet" "$P_RC/$P_ERR" "0/"
if [[ ! -e $SUDOERS ]]; then pass "the sudoers drop-in is gone again"; else fail "sudoers drop-in survived"; fi

# lsof is not on a stock Ubuntu but a later task installs it on this machine,
# after which "simplifying" the probe to `lsof +L1` would pass everything above.
# Put a hostile lsof first on PATH: it records that it was called, fails loudly,
# and the probe must neither call it nor lose its answer.
mkdir -p "$STUBS"
printf '#!/bin/sh\ntouch %s/lsof-was-called\necho "lsof stub: do not call me" >&2\nexit 99\n' "$STUBS" >"$STUBS/lsof"
chmod +x "$STUBS/lsof"
stub_out=$(PATH="$STUBS:$PATH" deleted_files_held_open "$MNT" 2>"$ERRF" || true)
is "with a failing lsof first on PATH the probe still answers" "$stub_out" "$holder_pid sleep $MNT/a-held"
is "...and wrote nothing to stderr" "$(<"$ERRF")" ""
if [[ ! -e $STUBS/lsof-was-called ]]; then pass "lsof was never invoked"; else fail "deleted_files_held_open called lsof"; fi

systemctl stop "$HOLDER.service"
is "nothing held once the holder is stopped" "$(deleted_files_held_open "$MNT" || true)" ""
no deleted_files_held_open "$MNT"
is "nothing held on the nested mount either" "$(deleted_files_held_open "$MNT/inner" || true)" ""
umount "$MNT/inner"
umount "$MNT"
no is_mountpoint "$MNT"

section "fstab_lines_missing_nofail"
FSTAB=$D/fstab
cat >"$FSTAB" <<'EOF'
# /dev/mapper/llwlvg-data commented out, no nofail
UUID=1111 / ext4 defaults 0 1
/dev/mapper/llwlvg-data /srv/data ext4 defaults 0 2
/dev/mapper/llwlvg-logs /srv/logs ext4 defaults,nofail 0 2
/dev/mapper/llwlvg-misc /srv/misc ext4 defaults,nofailsafe 0 2
EOF
is "flags only the matching line that lacks nofail" \
	"$(fstab_lines_missing_nofail 'llwlvg-(data|logs)' "$FSTAB" || true)" \
	"/dev/mapper/llwlvg-data /srv/data ext4 defaults 0 2"
ok quietly fstab_lines_missing_nofail 'llwlvg-data' "$FSTAB"
no fstab_lines_missing_nofail 'llwlvg-logs' "$FSTAB"
ok quietly fstab_lines_missing_nofail 'llwlvg-misc' "$FSTAB"
no fstab_lines_missing_nofail 'no-such-line' "$FSTAB"
no fstab_lines_missing_nofail 'llwlvg' /nonexistent/fstab
silent fstab_lines_missing_nofail 'llwlvg' /nonexistent/fstab
no fstab_lines_missing_nofail 'llwl-no-such-pattern-xyzzy'
silent fstab_lines_missing_nofail 'llwl-no-such-pattern-xyzzy'

section "LVM probes against a real volume group"
if command -v vgs >/dev/null 2>&1 && command -v lvs >/dev/null 2>&1; then
	wipefs -a -q "$LOOP"
	pvcreate -q "$LOOP" >/dev/null
	vgcreate -q "$TVG" "$LOOP" >/dev/null
	# lvcreate zeroes the new LV through its /dev node, which udev creates; on a
	# cold machine it has lost that race three times in ~16 runs ("device not
	# cleared"), even after udevadm settle. These LVs are never read for content,
	# so skip the zeroing (-Zn -Wn) rather than retry, and wait for the node
	# before mkfs.
	udevadm settle
	ok vg_exists "$TVG"
	no lv_exists "$TVG" "$TLV"
	free0=$(vg_free_extents "$TVG" || true)
	if [[ $free0 =~ ^[0-9]+$ ]] && ((free0 > 8)); then pass "vg_free_extents prints a count ($free0)"; else fail "vg_free_extents printed '$free0'"; fi
	lvcreate -q -y -Zn -Wn -n "$TLV" -l 8 "$TVG" >/dev/null
	ok lv_exists "$TVG" "$TLV"
	no lv_exists "$TVG" nosuchlv
	no lv_exists nosuchvg "$TLV"
	silent lv_exists "$TVG" nosuchlv
	is "vg_free_extents drops by exactly the extents allocated" "$(vg_free_extents "$TVG" || true)" $((free0 - 8))
	lvcreate -q -y -Zn -Wn -n "${TLV}2" -l 100%FREE "$TVG" >/dev/null
	is "vg_free_extents is 0 for a full VG" "$(vg_free_extents "$TVG" || true)" 0
	udevadm settle
	for _ in {1..50}; do [[ -e /dev/$TVG/$TLV ]] && break; sleep 0.1; done
	mkfs.ext4 -q "/dev/$TVG/$TLV"
	mount "/dev/$TVG/$TLV" "$MNT"
	is "fs_of names the logical volume's mapper node" "$(fs_of "$MNT" || true)" "/dev/mapper/$TVG-$TLV"
	umount "$MNT"
	lvremove -qf "$TVG" >/dev/null
	no lv_exists "$TVG" "$TLV"
	vgremove -qf "$TVG" >/dev/null
	no vg_exists "$TVG"
	is "vg_free_extents is back to 0 once the VG is gone" "$(vg_free_extents "$TVG" || true)" 0
	pvremove -qf "$LOOP" >/dev/null
else
	skip "no lvm2 here -- the real-volume-group probe tests are skipped"
fi

# exits_1 CMD... -- the answer must be exactly 1, not just "not 0". `no` accepts
# any non-zero status, and 2 ("could not look") is a different answer.
exits_1() {
	local rc=0
	"$@" >/dev/null 2>&1 || rc=$?
	if ((rc == 1)); then pass "exit 1: $*"; else fail "$* exited $rc, want 1"; fi
}

# one_partition FILE -- write an MBR with a single 32 MB partition at sector
# 2048 by hand. The machine has no fdisk, sfdisk or parted (the lab has the
# learner install those), and writing the 16-byte entry and the 55 AA signature
# directly needs nothing but dd.
one_partition() {
	printf '\x00\x00\x02\x00\x8e\xfe\xff\xff\x00\x08\x00\x00\x00\x00\x01\x00' |
		dd of="$1" bs=1 seek=446 conv=notrunc status=none
	printf '\x55\xaa' | dd of="$1" bs=1 seek=510 conv=notrunc status=none
}

# vg_is_ours is the gate that decides whether teardown may vgremove, so each
# way a group can fail to be ours is pinned, and so is the partial case, where
# a group is half on the lab's image and half somewhere else.
section "vg_is_ours: absent, on our image, elsewhere, and half and half"
if command -v vgs >/dev/null 2>&1 && command -v lvs >/dev/null 2>&1; then
	truncate -s 64M "$IMG2"
	LOOP2=$(losetup --find --show "$IMG2")
	wipefs -a -q "$LOOP" "$LOOP2"
	pvcreate -q "$LOOP" "$LOOP2" >/dev/null
	exits_1 vg_is_ours "$TVG" "$IMG"
	silent vg_is_ours "$TVG" "$IMG"
	exits_1 shadowed vg_is_ours "$TVG" "$IMG"
	vgcreate -q "$TVG" "$LOOP" >/dev/null
	ok vg_is_ours "$TVG" "$IMG"
	silent vg_is_ours "$TVG" "$IMG"
	exits_1 vg_is_ours "$TVG" "$IMG2"
	exits_1 vg_is_ours "$TVG" /nonexistent/llwl.img
	exits_1 vg_is_ours nosuchvg "$IMG"
	as_u_probe vg_is_ours "$TVG" "$IMG"
	cannot_look "vg_is_ours as an unprivileged user with no sudo ticket"
	vgremove -qf "$TVG" >/dev/null
	vgcreate -q "$TVG" "$LOOP2" >/dev/null
	exits_1 vg_is_ours "$TVG" "$IMG"
	ok vg_is_ours "$TVG" "$IMG2"
	vgextend -q "$TVG" "$LOOP" >/dev/null
	exits_1 vg_is_ours "$TVG" "$IMG"
	exits_1 vg_is_ours "$TVG" "$IMG2"
	vgremove -qf "$TVG" >/dev/null
	pvremove -qf "$LOOP" "$LOOP2" >/dev/null
	# The partition form: a PV on loopNpM of our image is ours; one on a
	# partition of another image is not. Needs the device re-attached with
	# --partscan so the partition nodes exist.
	losetup -d "$LOOP" "$LOOP2"
	wipefs -a -q "$IMG" "$IMG2"
	one_partition "$IMG"
	one_partition "$IMG2"
	LOOP=$(losetup --find --show --partscan "$IMG")
	LOOP2=$(losetup --find --show --partscan "$IMG2")
	udevadm settle
	for _ in {1..50}; do [[ -b ${LOOP}p1 && -b ${LOOP2}p1 ]] && break; sleep 0.1; done
	pvcreate -q "${LOOP}p1" "${LOOP2}p1" >/dev/null
	vgcreate -q "$TVG" "${LOOP}p1" >/dev/null
	ok vg_is_ours "$TVG" "$IMG"
	exits_1 vg_is_ours "$TVG" "$IMG2"
	vgremove -qf "$TVG" >/dev/null
	vgcreate -q "$TVG" "${LOOP2}p1" >/dev/null
	exits_1 vg_is_ours "$TVG" "$IMG"
	ok vg_is_ours "$TVG" "$IMG2"
	vgremove -qf "$TVG" >/dev/null
	pvremove -qf "${LOOP}p1" "${LOOP2}p1" >/dev/null
	losetup -d "$LOOP2"
	wipefs -a -q "$LOOP" 2>/dev/null
	rm -f "$IMG2"
else
	skip "no lvm2 here -- the vg_is_ours tests are skipped"
fi

# `no` accepts any non-zero status, but callers (and `set -e` scripts that
# test `$?`) were promised 1 -- vgs says 5, mountpoint says 32.
section "an absent subject answers exactly 1"
exits_1 vg_exists nosuchvg
exits_1 lv_exists nosuchvg nosuchlv
exits_1 shadowed vg_exists nosuchvg
exits_1 vg_is_ours nosuchvg "$IMG"
exits_1 is_mountpoint /etc
exits_1 loop_device_for /nonexistent/llwl.img
exits_1 fs_of /nonexistent/llwl
exits_1 deleted_files_held_open /nonexistent/llwl
exits_1 fstab_lines_missing_nofail x /nonexistent/fstab

section "loop device is released"
losetup -d "$LOOP"
is "loop_device_for finds nothing once detached" "$(loop_device_for "$IMG" || true)" ""
no loop_device_for "$IMG"

finish
