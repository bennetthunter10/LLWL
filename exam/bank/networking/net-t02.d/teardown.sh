#!/usr/bin/env bash
#
# Exam task net-t02 -- teardown. Runs as root, through the exam runner.
#
# Put back, in this order: whatever the share is mounted on (an NFS mount is a
# live connection to the server on this same machine, and would block removing
# its directories); the share's entries in the kernel's export table, one client
# at a time and only for this path ("exportfs -au" would also drop anything an
# administrator exported by hand); the files and directories the manifest lists;
# /etc/exports.d if setup made it and nothing else has put anything in it; and
# the NFS services that were not running before setup. Setup wrote their state in
# the manifest as notes, which the standard teardown drops, so they are read first.
#
# A learner may have changed the export, deleted the files, or mounted the share
# somewhere else: none of that stops the walk. Lines that name the share in
# /etc/exports or another drop-in are not ours to remove and are only named.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

SERVICES=(rpcbind.socket rpcbind.service nfs-mountd.service nfs-idmapd.service rpc-statd.service nfs-server.service)

# A teardown with no record of a plant has nothing to give back.
if ! task_manifest_has path "$SHARE"; then
	info "net-t02 was not planted here; nothing to remove."
	exit 0
fi

dir_created=no
task_note_get exports-dir-created= >/dev/null && dir_created=yes
declare -A was=()
for svc in "${SERVICES[@]}"; do
	was[$svc]=$(task_note_get "service-was-active:$svc=" || true)
done

rc=0

# 1. Unmount. Lazily if it will not go, so that the directory can be removed; a
#    mount that is still there after that is reported, and then the share's
#    directories are left alone (the standard teardown refuses a path with a
#    mount under it).
for t in $(nfs_mounts_of_share) "$MNT"; do
	mountpoint -q -- "$t" 2>/dev/null || continue
	info "unmounting $t"
	timeout 30 umount -- "$t" 2>/dev/null || timeout 30 umount -l -- "$t" 2>/dev/null || {
		warn "could not unmount $t."
		rc=1
	}
done

# 2. The export table, for this path only. "exportfs -u" takes one client at a
#    time; "<world>" is how the list spells "*".
while read -r client _; do
	[[ -n $client ]] || continue
	[[ $client != '<world>' ]] || client='*'
	exportfs -u "$client:$SHARE" 2>/dev/null || warn "could not take $SHARE out of the export table for $client."
done < <(export_entries)

# 3. Files and directories. The note lines go with it.
task_teardown_standard || rc=$?

# 4. The directory for drop-ins, if this task made it. Never rm -r: rmdir only
#    succeeds when it is empty, which is the only case where it is ours alone.
if [[ $dir_created == yes && -d $EXPORTS_DIR && ! -L $EXPORTS_DIR ]]; then
	rmdir -- "$EXPORTS_DIR" 2>/dev/null || warn "$EXPORTS_DIR is not empty and was left in place."
fi

# 5. The services. Only the ones this task started. They depend on each other
#    (stopping nfs-mountd stops nfs-server, and stopping nfs-server runs
#    "exportfs -au"), so what is stopped is decided before anything is:
#    if nfs-server was not running before and the export table now holds
#    something besides this share, somebody has put it to use, and none of the
#    services is stopped. Otherwise nfs-server goes first, then the others.
keep_running=no
if [[ ${was[nfs-server.service]} == no ]] && systemctl is-active --quiet -- nfs-server.service 2>/dev/null; then
	if [[ -n $(exportfs -s 2>/dev/null) ]]; then
		warn "the NFS services were not running before the task, but the export table is not empty now; they were left running."
		keep_running=yes
	fi
fi
if [[ $keep_running == no ]]; then
	for svc in nfs-server.service rpc-statd.service nfs-idmapd.service nfs-mountd.service rpcbind.service rpcbind.socket; do
		[[ ${was[$svc]} == no ]] || continue
		if systemctl is-active --quiet -- "$svc" 2>/dev/null; then
			systemctl stop -- "$svc" >/dev/null 2>&1 || warn "could not stop $svc."
		fi
	done
fi

# 6. A line for the share that the learner put in /etc/exports, or in a drop-in
#    of their own, would export a path that no longer exists at the next boot.
#    Setup refuses to start while one is there, so it is the learner's addition
#    to a file that is not ours, and it names a path in this task's own
#    namespace: only those lines are removed, and the file stays.
while IFS= read -r f; do
	if strip_share_lines "$f"; then
		info "removed the line for $SHARE from $f"
	else
		warn "$f has a line for $SHARE that this task could not remove; it was left in place."
	fi
done < <(foreign_config_files)

exit "$rc"
