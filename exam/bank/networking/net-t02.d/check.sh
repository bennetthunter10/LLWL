#!/usr/bin/env bash
#
# Exam task net-t02 -- check. Runs as the learner, never as root.
#
# Behavioural: the share must really mount from this machine and read back, and
# it must be exported in a way that is still as narrow as it was, both in the
# kernel's table (what is served now) and in the files exportfs reads at boot
# (what is served after a restart), so a fix that is not saved fails, and so does
# one that opens the share to everybody. Reading the table and mounting need root,
# so those, and only those, go through "sudo -n"; the test mount is unmounted on
# every way out of this script.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

refuse_root
need_linux
need_cmd systemctl
need_cmd findmnt
need_cmd timeout
if ! sudo -n true 2>/dev/null; then
	info "This checker reads the export table and mounts the share, so it needs sudo once."
	sudo -v || die "no sudo available"
fi
NFS_PRIV=(sudo -n)
# exportfs and mount.nfs live in /usr/sbin, which a learner's own PATH may not
# have, so they are looked for the way they are run: through sudo.
for c in exportfs mount.nfs; do
	sudo -n sh -c "command -v $c" >/dev/null 2>&1 || die "$c is not installed (apt install nfs-kernel-server)."
done

mounted_by_us=0
cleanup() {
	((mounted_by_us)) || return 0
	sudo -n timeout 20 umount -- "$MNT" 2>/dev/null || sudo -n timeout 20 umount -l -- "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

# every_entry_is_narrow LABEL -- reads "CLIENT OPTIONS" lines on stdin: 0 (and
# prints nothing) if there is at least one and each is this machine only and
# without write or root access; otherwise prints the first reason and returns 1.
every_entry_is_narrow() {
	local label=$1 client opts n=0
	while read -r client opts; do
		n=$((n + 1))
		if ! client_is_this_machine "$client"; then
			printf '%s exports %s to %s, which is not just this machine' "$label" "$SHARE" "$client"
			return 1
		fi
		if ! options_are_read_only "$opts"; then
			printf '%s exports %s with (%s), which allows more than reading' "$label" "$SHARE" "$opts"
			return 1
		fi
	done
	if ((n == 0)); then
		printf '%s does not export %s to this machine at all' "$label" "$SHARE"
		return 1
	fi
	return 0
}

section "the NFS share $SHARE"

if systemctl is-active --quiet nfs-server.service 2>/dev/null; then
	pass "the NFS server is running"
else
	fail "the NFS server is not running"
fi

if why=$(export_entries | every_entry_is_narrow "the running server"); then
	pass "the running server exports $SHARE to this machine, read-only, and to no one wider"
else
	fail "$why"
fi

if why=$(config_entries | every_entry_is_narrow "the configuration"); then
	pass "the saved configuration exports $SHARE to this machine, read-only, and to no one wider"
else
	fail "$why (it would not survive a restart)"
fi

# The mount itself. Something left on the mount point by the learner is theirs
# to have tidied: an NFS mount of the share is replaced, anything else is a
# failure rather than something to unmount.
others=$(other_share_mounts)
if [[ -n $others ]]; then
	info "(the share is also mounted at ${others//$'\n'/, }; that is left as it is)"
fi
if mountpoint -q -- "$MNT" 2>/dev/null && ! share_mounted_on_mnt; then
	fail "something that is not an NFS mount of the share is mounted on $MNT"
else
	if share_mounted_on_mnt; then
		sudo -n timeout 20 umount -- "$MNT" 2>/dev/null || sudo -n timeout 20 umount -l -- "$MNT" 2>/dev/null || true
	fi
	if err=$(mount_share 2>&1); then
		mounted_by_us=1
		pass "127.0.0.1:$SHARE mounts on $MNT"
		fstype=$(timeout 10 findmnt -n -o FSTYPE -- "$MNT" 2>/dev/null || true)
		if [[ $fstype == nfs4 ]]; then
			pass "$MNT is an NFSv4 mount"
		else
			fail "$MNT is '$fstype', not an NFSv4 mount"
		fi
		if share_reads_ok; then
			pass "the file on the share reads back through the mount"
		else
			fail "the file on the share does not read back through $MNT"
		fi
	else
		fail "mounting 127.0.0.1:$SHARE on $MNT fails: ${err##*$'\n'}"
	fi
fi

finish
