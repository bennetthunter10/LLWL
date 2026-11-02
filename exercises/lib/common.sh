# shellcheck shell=bash
#
# Shared helpers for LLWL lab scripts. Source this file, don't execute it:
#
#     source "$(dirname "$0")/../lib/common.sh"
#
# Everything here is deliberately plain POSIX-ish bash. You are meant to read it.

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

# Colour only when we're talking to a real terminal, and honour NO_COLOR.
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
	C_RED=$'\033[31m'
	C_GREEN=$'\033[32m'
	C_YELLOW=$'\033[33m'
	C_BOLD=$'\033[1m'
	C_OFF=$'\033[0m'
else
	C_RED='' C_GREEN='' C_YELLOW='' C_BOLD='' C_OFF=''
fi

LLWL_PASS=0
LLWL_FAIL=0

section() { printf '\n%s%s%s\n' "$C_BOLD" "$1" "$C_OFF"; }
pass() {
	LLWL_PASS=$((LLWL_PASS + 1))
	printf '  %sPASS%s  %s\n' "$C_GREEN" "$C_OFF" "$1"
}
fail() {
	LLWL_FAIL=$((LLWL_FAIL + 1))
	printf '  %sFAIL%s  %s\n' "$C_RED" "$C_OFF" "$1"
}
skip() { printf '  %sSKIP%s  %s\n' "$C_YELLOW" "$C_OFF" "$1"; }
note() { printf '        %s\n' "$1"; }
info() { printf '%s\n' "$1"; }
warn() { printf '%s%s%s\n' "$C_YELLOW" "$1" "$C_OFF" >&2; }

# Print a message and give up.
die() {
	printf '%s%s%s\n' "$C_RED" "$1" "$C_OFF" >&2
	exit 1
}

# Print the tally. Returns 0 only if nothing failed, so callers can do:
#     if finish; then exit 0; else exit 1; fi
finish() {
	printf '\n%s%d passed, %d failed%s\n' "$C_BOLD" "$LLWL_PASS" "$LLWL_FAIL" "$C_OFF"
	((LLWL_FAIL == 0))
}

# ---------------------------------------------------------------------------
# Preconditions
# ---------------------------------------------------------------------------

need_cmd() {
	command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_linux() {
	[[ $(uname -s) == Linux ]] || die "these labs only run on Linux (you are on $(uname -s))"
}

need_root() {
	[[ $EUID -eq 0 ]] || die "this script must run as root:  sudo $0"
}

refuse_root() {
	[[ $EUID -ne 0 ]] || die "run this as your normal user, not with sudo -- it tests what YOU can do"
}

# ---------------------------------------------------------------------------
# Inspecting permissions
# ---------------------------------------------------------------------------

# Numeric mode with no leading zero: 644, 2750, 1770 ...
mode_of() { stat -c '%a' -- "$1"; }
owner_of() { stat -c '%U:%G' -- "$1"; }
user_of() { stat -c '%U' -- "$1"; }
group_of() { stat -c '%G' -- "$1"; }

# has_bits <mode> <octal-mask> -- true if ANY bit in the mask is set.
#   has_bits 644 2   -> is it world-writable?
#   has_bits 2750 2000 -> is the setgid bit set?
has_bits() {
	local mode=$((8#$1)) mask=$((8#$2))
	((mode & mask))
}

# True if the CURRENT process really carries the named group.
#
# This is not the same question as "is the user listed in /etc/group". Group
# membership is baked into a process when it is created, so a shell that was
# already running when you ran `gpasswd -a` will never see the new group.
# /proc/self/status is the honest source for what this process actually has.
session_has_group() {
	local gid line
	gid=$(getent group "$1" | cut -d: -f3)
	[[ -n $gid ]] || return 1
	line=$(grep -E '^(Groups|Gid):' /proc/self/status || true)
	line=${line//$'\t'/ }
	line=${line//$'\n'/ }
	[[ " $line " == *" $gid "* ]]
}

# True if the named user is listed as a member of the group in the user database.
user_in_group() {
	local user=$1 group=$2
	getent group "$group" | cut -d: -f4 | tr ',' '\n' | grep -qx -- "$user"
}

# ---------------------------------------------------------------------------
# Asking what an account can actually do
#
# Lab 2 onwards, the interesting question is not "what mode is this file" but
# "can this person open it". Those are different questions -- group membership,
# ACLs and the traversability of every parent directory all sit in between --
# and the only honest way to answer the second one is to go and try it.
#
# Every helper here is safe to call for an account that does not exist: you get
# "no, they cannot", not an error. That matters because the learner is halfway
# through creating these people while the checker is running.
#
# Two rules for using them:
#
#   * Every probe returns 1 for "no". Under `set -e` a bare call to one would
#     kill the script, so only ever call them in an `if`, `&&`, `||` or `!`.
#
#   * Every sudo here is `sudo -n`. Without -n, a caller who needs a password
#     gets a prompt in the middle of a probe, and a checker that hangs waiting
#     for input is worse than one that says "no". With -n, sudo fails at once
#     when it has no ticket. That is why check.sh runs `sudo -v` once up front,
#     while a human is there to type the password: the ticket it caches is what
#     lets these probes run silently afterwards.
# ---------------------------------------------------------------------------

user_exists() { getent passwd "$1" >/dev/null 2>&1; }

# Run a command as somebody else. Needs a sudo ticket already in hand (see above).
as_user() {
	local u=$1
	shift
	user_exists "$u" || return 1
	sudo -n -u "$u" -- "$@"
}

can_user_read() { as_user "$1" test -r "$2" 2>/dev/null; }
can_user_write() { as_user "$1" test -w "$2" 2>/dev/null; }

# On a directory, x is the right to go *through* it and r is the right to see
# the names in it. They are genuinely separate powers, so ask separately.
can_user_traverse() { as_user "$1" test -x "$2" 2>/dev/null; }
can_user_list() { as_user "$1" ls -- "$2" >/dev/null 2>&1; }

# The only way to know whether somebody can put a file somewhere is to have them
# put one there. Cleans up after itself as root, because the probe file may well
# belong to somebody the caller cannot touch.
can_user_create() {
	local u=$1 dir=$2 probe rc=0
	user_exists "$u" || return 1
	probe="$dir/.llwl-probe-$$-${RANDOM}"
	as_user "$u" touch -- "$probe" 2>/dev/null || rc=1
	sudo -n rm -f -- "$probe" 2>/dev/null || true
	return $rc
}

# Prints the group a file gets when this user creates it here. That is how you
# tell a setgid directory from a directory somebody chgrp'd once by hand.
new_file_group() {
	local u=$1 dir=$2 probe g=''
	user_exists "$u" || return 1
	probe="$dir/.llwl-probe-$$-${RANDOM}"
	if as_user "$u" touch -- "$probe" 2>/dev/null; then
		# stat needs root: the caller is usually not in the group, so cannot
		# search the directory the probe file is in.
		g=$(sudo -n stat -c '%G' -- "$probe" 2>/dev/null || true)
	fi
	sudo -n rm -f -- "$probe" 2>/dev/null || true
	[[ -n $g ]] || return 1
	printf '%s\n' "$g"
}

login_shell_of() { getent passwd "$1" | cut -d: -f7; }

# Field 8 of /etc/shadow is the expiry date in days since 1970-01-01. Empty
# means "never". This is the only place an expired account is visible, which is
# exactly why an expired account is such a confusing thing to be handed.
#
# The date is the first day the account is DISABLED, not the last day it works.
# Observed on Ubuntu 24.04 (Sep 2026): with the expiry set to today's day number,
# `su` refuses with "Your account has expired"; set to tomorrow, it is allowed.
# So "expired" means exp <= today. (shadow counts UTC days, so use `date +%s`.)
#
# Three answers, not two: 0 expired, 1 not expired, 2 cannot tell. Reading
# /etc/shadow needs root, and every other probe in this file can answer a
# missing sudo ticket with "no, they cannot", which is honest whatever the
# truth is. This one cannot: "no" here means "not expired", which is a claim
# about the ACCOUNT rather than about us, and it is the wrong one. A caller
# that got it would report an expired account as a problem with the login
# shell, and nobody can get from that message back to the real cause. So say
# so out loud and answer 2 -- still false to `if`, for every caller that only
# wants yes or no, but not a lie.
account_expired() {
	local exp today
	user_exists "$1" || return 1
	if [[ $EUID -ne 0 ]] && ! sudo -n true 2>/dev/null; then
		warn "cannot read $1's expiry date: that needs root and there is no sudo ticket. Run 'sudo -v' and try again -- until then an expired account is indistinguishable from a working one."
		return 2
	fi
	exp=$(sudo -n getent shadow "$1" 2>/dev/null | cut -d: -f8)
	[[ -n $exp ]] || return 1
	today=$(($(date +%s) / 86400))
	((exp <= today))
}

# Behavioural: actually try to start a login shell as them.
#
# The account_expired guard is NOT redundant -- do not delete it. Verified on
# Ubuntu 24.04 (Sep 2026), as both root and an ordinary user:
# `sudo -u <expired-user> -i true` SUCCEEDS.
#
# What sudo does catch is the OTHER planted defect, and not by inspecting the
# shell -- it execs it, and /usr/sbin/nologin is a program that prints "This
# account is currently not available." and exits non-zero (nologin(8)). What
# sudo does NOT do is refuse on the target's expiry date -- that is the
# measured outcome, and whether anything on that path so much as reads the
# date was not measured at all. `su - <expired-user>` does refuse, with "Your
# account has expired; please contact your system administrator." / "su:
# Authentication failure". So without the guard this probe would say "can log
# in" for someone who cannot. Do not replace the guard with a claim about what
# sudo "cannot" do.
#
# Side effect: `sudo -i` opens a real login session, so systemd starts a
# per-user manager for the target, and it outlives this call by a moment.
# `userdel` refuses to delete an account while that is running ("userdel: user
# X is currently used by process N"). Anything that may have called this probe
# on an account and later deletes it must use delete_user, below, not bare userdel.
can_user_login() {
	local u=$1
	user_exists "$u" || return 1
	! account_expired "$u" || return 1
	sudo -n -u "$u" -i true >/dev/null 2>&1
}

# Delete an account, first ending any login session (see can_user_login), and
# retry for up to ten seconds while systemd tears the user manager down. Needs
# root. Succeeds if the account is gone at the end -- userdel's own exit status
# is not trusted, because it can report failure (no mail spool) after having
# done the job. Warns, rather than looping forever or staying silent, if the
# account will not go.
delete_user() { _delete_user_retrying "$1" --remove; }

# The same, but leaves the home directory alone. For an account whose home is
# not one the caller is willing to delete (or does not exist): it still needs
# the session teardown and the retry, or it survives because a user manager
# was still running.
delete_user_keep_home() { _delete_user_retrying "$1"; }

# Shared mechanism: _delete_user_retrying NAME [--remove]
_delete_user_retrying() {
	local u=$1
	shift
	user_exists "$u" || return 0
	loginctl terminate-user "$u" 2>/dev/null || true
	for _ in {1..20}; do
		userdel "$@" -- "$u" 2>/dev/null || true
		user_exists "$u" || return 0
		sleep 0.5
	done
	warn "could not delete account $u"
	return 1
}

uid_of() { id -u "$1" 2>/dev/null; }
uid_has_name() { getent passwd "$1" >/dev/null 2>&1; }

# Ask the sudo policy what it would allow, without running anything.
sudo_permits() {
	local u=$1
	shift
	user_exists "$u" || return 1
	sudo -n -l -U "$u" -- "$@" >/dev/null 2>&1
}

acl_of() { getfacl --absolute-names --omit-header -- "$1" 2>/dev/null; }

# ACLs need both the setfacl tool and a filesystem mounted with acl support.
# Neither is guaranteed, so anything that depends on them must skip rather than
# fail when they are missing.
have_working_acls() {
	local dir=$1 probe rc=0
	command -v setfacl >/dev/null 2>&1 || return 1
	command -v getfacl >/dev/null 2>&1 || return 1
	probe="$dir/.llwl-acl-probe-$$"
	sudo -n touch -- "$probe" 2>/dev/null || return 1
	sudo -n setfacl -m u:root:rw -- "$probe" >/dev/null 2>&1 || rc=1
	sudo -n rm -f -- "$probe" 2>/dev/null || true
	return $rc
}

# ---------------------------------------------------------------------------
# Inspecting storage
#
# Lab 3 onwards the question is no longer "what are the permissions" but "what
# is this disk made of, and where did the space go". Same rules as the account
# probes above: every probe returns 1 for "no", says nothing on stderr when the
# thing it was asked about is absent, and is meant to be called inside an `if`.
#
# LVM and /proc/<pid>/fd both want root. Like the sudo probes, these use
# `sudo -n` when the caller is not root, so a missing ticket is an answer and
# not a hang -- see the note above can_user_read about running `sudo -v` first.
# ---------------------------------------------------------------------------

# Run a command as root, from root or through a sudo ticket already in hand.
_as_root() {
	if [[ $EUID -eq 0 ]]; then
		"$@"
	else
		sudo -n "$@"
	fi
}

# LVM is an optional package (lvm2). Everything below that asks LVM a question
# checks this first, so a machine without it answers "no" rather than "not found".
have_lvm() {
	command -v vgs >/dev/null 2>&1 && command -v lvs >/dev/null 2>&1
}

# LVM will not even say whether a group exists to somebody who is not root, so
# "I could not look" must not be allowed to read as "it is not there" -- the same
# reasoning as account_expired. These three answer 2 for "cannot look" (still
# false to `if`), after saying so on stderr. With no LVM tools installed there
# is nothing to look at, which is an honest "no".
_cannot_look_at_lvm() {
	[[ $EUID -eq 0 ]] && return 1
	sudo -n true 2>/dev/null && return 1
	warn "cannot ask LVM about volume groups: that needs root and there is no sudo ticket. Run 'sudo -v' and try again -- until then \"it is not there\" cannot be trusted."
	return 0
}

vg_exists() {
	have_lvm || return 1
	! _cannot_look_at_lvm || return 2
	_as_root vgs --noheadings -o vg_name -- "$1" >/dev/null 2>&1 || return 1
}

lv_exists() {
	have_lvm || return 1
	! _cannot_look_at_lvm || return 2
	_as_root lvs --noheadings -o lv_name -- "$1/$2" >/dev/null 2>&1 || return 1
}

# Free physical extents in a volume group, as a bare integer. A group that does
# not exist has none, so it prints 0 rather than nothing: callers do arithmetic
# on this. Extents, not megabytes, because that is the unit lvcreate -l takes.
#
# "Could not look" is NOT 0: it prints nothing and returns 2, so a caller can
# tell a full group from a group it was not allowed to read.
vg_free_extents() {
	local n=''
	if have_lvm; then
		! _cannot_look_at_lvm || return 2
		n=$(_as_root vgs --noheadings -o vg_free_count -- "$1" 2>/dev/null || true)
		n=${n//[[:space:]]/}
	fi
	[[ $n =~ ^[0-9]+$ ]] || n=0
	printf '%s\n' "$n"
}

# The loop device(s) a file is attached to, one per line, or nothing and 1.
loop_device_for() {
	local out
	out=$(losetup --noheadings -O NAME -j "$1" 2>/dev/null) || return 1
	out=$(awk 'NF { print $1 }' <<<"$out")
	[[ -n $out ]] || return 1
	printf '%s\n' "$out"
}

# Is volume group VG this lab's? Whether a name may be acted on cannot be told
# from the name: the question is whether the group lives on the lab's own disk
# image. It does if it has physical volumes and EVERY one of them sits on a loop
# device backed by IMAGE (the device itself or one of its partitions, loopNpM).
# Any PV elsewhere, or a group with no PVs, is somebody else's -- or absent.
#
#     vg_is_ours VG IMAGE
#
# Three-valued, like vg_exists: 0 ours, 1 not ours (including absent), 2 could
# not look (not root, no sudo ticket), which a caller deciding whether to act
# must never read as "not ours" or as "ours". setup.sh refuses to build over a
# group this says is not ours, and teardown.sh will not remove one.
vg_is_ours() {
	local vg=$1 image=$2 pv dev ours found=no devs
	have_lvm || return 1
	! _cannot_look_at_lvm || return 2
	devs=$(loop_device_for "$image" 2>/dev/null || true)
	while read -r pv; do
		[[ -n $pv ]] || continue
		found=yes
		ours=no
		for dev in $devs; do
			[[ $pv == "$dev" || $pv =~ ^"$dev"p[0-9]+$ ]] && ours=yes
		done
		[[ $ours == yes ]] || return 1
	done < <(_as_root pvs --noheadings -o pv_name --select "vg_name=$vg" 2>/dev/null | tr -d ' ')
	[[ $found == yes ]] || return 1
}

is_mountpoint() { mountpoint -q -- "$1" 2>/dev/null || return 1; }

# The device the filesystem holding PATH is mounted from. PATH need not be the
# mountpoint itself. findmnt appends the subvolume or bind-mounted directory in
# brackets for some roots (/dev/vdb1[/scon/...]); that is not part of the device.
fs_of() {
	local src
	src=$(findmnt -n -o SOURCE --target "$1" 2>/dev/null) || return 1
	src=${src%%\[*}
	[[ -n $src ]] || return 1
	printf '%s\n' "$src"
}

# The walk itself, split out so it can be handed to a root shell whole. Prints
# "pid command path" once per file, for every deleted file some process holds
# open on the same filesystem as $1.
#
# This is what `lsof +L1` reports, done without lsof: the README teaches lsof
# because that is what people reach for, but it is not installed on a stock
# Ubuntu and the checker has to work before the learner has installed it. A
# deleted file still held open is a symlink in /proc/<pid>/fd whose target ends
# in " (deleted)".
#
# "On the same filesystem" is decided by device number, not by path prefix. A
# prefix would blame /srv/data for a file on a different filesystem mounted at
# /srv/data/sub, and would miss a file reached through a bind mount.
_held_open_walk() {
	local mnt=$1 dev fd target pid comm line found=1
	local -A seen=()
	dev=$(stat -c '%d' -- "$mnt" 2>/dev/null) || return 1
	while IFS= read -r fd; do
		target=$(readlink -- "$fd" 2>/dev/null) || continue
		[[ $(stat -L -c '%d' -- "$fd" 2>/dev/null) == "$dev" ]] || continue
		pid=${fd#/proc/}
		pid=${pid%%/*}
		comm=$(cat -- "/proc/$pid/comm" 2>/dev/null) || continue
		line="$pid $comm ${target% (deleted)}"
		[[ -z ${seen[$line]:-} ]] || continue
		seen[$line]=1
		printf '%s\n' "$line"
		found=0
	done < <(find /proc/[0-9]*/fd -maxdepth 1 -type l -lname '* (deleted)' 2>/dev/null)
	return $found
}

# Prints "pid command path" for each deleted file still held open on the
# filesystem holding $1, and returns 0; prints nothing and returns 1 if there is
# none. Answers 2 when it cannot look: other people's descriptors need root, and
# "nothing is held open" would be the wrong thing to claim without it (compare
# account_expired).
deleted_files_held_open() {
	if [[ $EUID -eq 0 ]]; then
		_held_open_walk "$1"
	elif sudo -n true 2>/dev/null; then
		sudo -n bash -c "$(declare -f _held_open_walk); _held_open_walk \"\$1\"" _ "$1"
	else
		warn "cannot look for deleted files held open: that needs root and there is no sudo ticket. Run 'sudo -v' and try again -- until then \"nothing is held open\" cannot be trusted."
		return 2
	fi
}

# Lines of FSTAB (default /etc/fstab) that match the extended regex PATTERN and
# do not carry the nofail option. Comments and blank lines never count. Without
# nofail a missing device drops the machine into emergency mode at boot, which
# is the one place a learner cannot easily fix it. Returns 1 if there are none.
fstab_lines_missing_nofail() {
	local pattern=$1 file=${2:-/etc/fstab} line found=1
	local -a fields
	[[ -r $file ]] || return 1
	while IFS= read -r line || [[ -n $line ]]; do
		[[ $line =~ ^[[:space:]]*(#|$) ]] && continue
		[[ $line =~ $pattern ]] || continue
		read -ra fields <<<"$line"
		[[ ",${fields[3]:-}," == *,nofail,* ]] && continue
		printf '%s\n' "$line"
		found=0
	done <"$file"
	return $found
}
