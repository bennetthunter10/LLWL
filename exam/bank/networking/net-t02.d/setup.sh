#!/usr/bin/env bash
#
# Exam task net-t02 -- setup. Runs as root, through the exam runner.
#
# Plants an NFS export that offers the share to the wrong client:
#
#   * /srv/llwl-exam-share is a new directory with one readable file in it;
#   * /etc/exports.d/llwl-exam-share.exports exports it read-only to
#     192.0.2.0/24, a documentation-only network no real client is ever on, and
#     the kernel's export table is told so, so the server is "serving" it;
#   * /mnt/llwl-exam-nfs is an empty mount point for the client side.
#
# The export is added to the kernel's table with a targeted "exportfs -o
# CLIENT:PATH" and never with "exportfs -r", which would rebuild the whole table
# and drop anything an administrator exported by hand. On a re-plant over a
# solved task the clients the earlier fix exported the share to are removed from
# the table the same way, one by one, and only for this path.
#
# nfs-kernel-server is a package, and its services belong to the machine. The
# NFS units that are active are written in the manifest BEFORE anything is
# started, so that teardown stops whatever has appeared since; none is ever
# enabled or disabled. Starting a stopped server runs "exportfs -r", which
# exports every live line of every exports file, so with the server stopped
# setup refuses (leaving nothing behind) when any other file holds one.
# /etc/exports.d may not exist: if setup makes it, it says so in the manifest,
# and teardown only ever rmdirs it. Everything is recorded before it is created,
# and nothing at all until the last refusal is behind it. Idempotent, and it
# refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

WRONG=192.0.2.0/24
DIR_NOTE=exports-dir-created=yes
SNAPSHOT_NOTE=nfs-snapshot=taken
UNIT_NOTE=nfs-was-active=

need_linux
need_root
need_cmd exportfs
need_cmd systemctl
need_cmd mount.nfs
need_cmd timeout

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is recorded or
# created, so that a refusal leaves no trace: nothing goes in the manifest until
# every refusal is behind us.
# ---------------------------------------------------------------------------

task_refuse_unowned "$SHARE" "$EXPORT_FILE" "$MNT" "$EXPORTS_NEW"
task_refuse_nondir "$SHARE" "$MNT" "$EXPORTS_DIR"
# Nothing else may already offer this path: another drop-in or /etc/exports, or
# the kernel's table (when this task has not been here before, whatever exports
# the path is somebody's).
# A re-plant over a task that ran before may find the learner's own line, from
# moving the export into /etc/exports: it names this task's private path, so it
# is removed; with no record of an earlier run it is somebody else's.
while IFS= read -r f; do
	if task_manifest_has path "$SHARE" && task_manifest_has path "$EXPORTS_NEW"; then
		if strip_share_lines "$f"; then
			info "removed the line for $SHARE from $f"
			continue
		fi
	fi
	die "$f already exports $SHARE and this task did not write it. Remove that line, then start the task again."
done < <(foreign_config_files)
if ! task_manifest_has path "$SHARE" && [[ -n $(export_entries) ]]; then
	die "$SHARE is already in the kernel's export table and this task did not put it there."
fi
if mountpoint -q -- "$MNT" 2>/dev/null && ! share_mounted_on_mnt; then
	die "something that is not this task's is mounted on $MNT. Unmount it, then start the task again."
fi
if ! task_manifest_has path "$MNT" && [[ -n $(nfs_mounts_of_share) ]]; then
	die "$SHARE is already mounted from this machine and this task did not mount it."
fi
# Starting a stopped NFS server runs "exportfs -r", which exports every live line
# of every exports file, and stopping it again runs "exportfs -au". So with the
# server stopped, anything an administrator has configured would be exported by
# this task and then left behind (or taken away). The task cannot run here.
if ! task_manifest_has note "$SNAPSHOT_NOTE" && ! systemctl is-active --quiet -- nfs-server.service 2>/dev/null; then
	live=$(foreign_live_exports)
	if [[ -n $live ]]; then
		die "the NFS server is not running and the exports files already hold live exports (${live%%$'\n'*} ...); starting the server would export them. The task cannot run here."
	fi
	table=$(exportfs -s 2>/dev/null || true)
	if [[ -n $table ]]; then
		die "the NFS server is not running but the kernel already holds exports ($table); the task cannot start it and put it back safely."
	fi
fi

# ---------------------------------------------------------------------------
# A re-plant over a task that has run before: nothing may stay mounted, and the
# share is taken out of the kernel's table for every client it is exported to.
# ---------------------------------------------------------------------------

for t in $(nfs_mounts_of_share); do
	info "unmounting $t"
	timeout 30 umount -- "$t" || timeout 30 umount -l -- "$t" || die "could not unmount $t."
done
if task_manifest_has path "$SHARE"; then
	while read -r client _; do
		[[ -n $client ]] || continue
		[[ $client != '<world>' ]] || client='*'
		exportfs -u "$client:$SHARE" || die "could not take $SHARE out of the export table for $client."
	done < <(export_entries)
fi

# ---------------------------------------------------------------------------
# The NFS units that are running now, written down before the first is started.
# Only the first run's answer counts: a re-plant finds them running because the
# task started them. Starting nfs-server pulls in more than its obvious
# neighbours, so the list is whatever is active, not a fixed set.
# ---------------------------------------------------------------------------

# The marker goes last: a setup stopped half way through the list leaves no
# marker, so the next run takes the snapshot again rather than trusting a short
# one (and teardown, without the marker, stops nothing).
if ! task_manifest_has note "$SNAPSHOT_NOTE"; then
	units=$(nfs_active_units) || die "could not list the NFS units that are running (systemctl list-units failed); the task cannot tell what to stop afterwards."
	while IFS= read -r unit; do
		[[ -n $unit ]] || continue
		task_claim note "$UNIT_NOTE$unit"
	done <<<"$units"
	task_manifest_add note "$SNAPSHOT_NOTE"
fi

# ---------------------------------------------------------------------------
# Record, then create. Parents before children: teardown walks the manifest
# backwards, so the export file goes first, then the mount point and the share.
# ---------------------------------------------------------------------------

task_claim path "$SHARE"
[[ -d $SHARE ]] || mkdir -- "$SHARE"
chmod 0755 -- "$SHARE"
rm -f -- "$SHARE/hello.txt"
printf '%s\n' "$HELLO" >"$SHARE/hello.txt"
chmod 0644 -- "$SHARE/hello.txt"

task_claim path "$MNT"
[[ -d $MNT ]] || mkdir -- "$MNT"
chmod 0755 -- "$MNT"

task_claim path "$EXPORTS_NEW"

if [[ ! -d $EXPORTS_DIR ]]; then
	task_claim note "$DIR_NOTE"
	mkdir -- "$EXPORTS_DIR"
	chmod 0755 -- "$EXPORTS_DIR"
fi
task_claim path "$EXPORT_FILE"
rm -f -- "$EXPORT_FILE"
cat >"$EXPORT_FILE" <<EXPORTS
# LLWL exam task net-t02: which machines may mount the share.
$SHARE $WRONG(ro,sync,no_subtree_check)
EXPORTS
chown root:root -- "$EXPORT_FILE"
chmod 0644 -- "$EXPORT_FILE"

# ---------------------------------------------------------------------------
# The server, if it was not running, and the export itself.
# ---------------------------------------------------------------------------

systemctl start -- nfs-server.service
exportfs -o ro,sync,no_subtree_check "$WRONG:$SHARE"

# ---------------------------------------------------------------------------
# Did it plant what it should? Exported, and to the wrong place only: a mount
# from this machine is refused. (The mount must not be left behind if it works.)
# ---------------------------------------------------------------------------

mine=$(export_entries)
if [[ $(wc -l <<<"$mine") -ne 1 || $mine != "$WRONG "* ]]; then
	die "the export table does not hold $SHARE for $WRONG alone ($mine); the task did not plant."
fi
if mount_share 2>/dev/null; then
	timeout 30 umount -- "$MNT" || true
	die "127.0.0.1 can mount $SHARE already; the task did not plant."
fi
