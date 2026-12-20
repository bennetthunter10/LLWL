# shellcheck shell=bash
#
# Names and probes for exam task net-t02. Source this file, don't execute it.
# Setup, teardown and the checker agree on the names, and the checker and the
# teardown ask the same questions about what is exported and to whom.

SHARE=/srv/llwl-exam-share
EXPORTS_MAIN=/etc/exports
EXPORTS_DIR=/etc/exports.d
EXPORT_FILE=$EXPORTS_DIR/llwl-exam-share.exports
# Where /etc/exports and the other drop-ins are rebuilt when a line is taken out
# of one (strip_share_lines). A fixed name, in the manifest, so that a teardown
# killed half way leaves a file the next teardown knows to remove.
EXPORTS_NEW=/etc/llwl-exam-exports.new
MNT=/mnt/llwl-exam-nfs
HELLO='llwl-exam-net-t02: the share is readable'

# NFS_PRIV -- a command to put in front of exportfs, set by a caller that is not
# root (the checker sets it to sudo -n): reading the export table needs root.
NFS_PRIV=()

# export_entries -- every client the kernel is exporting SHARE to, one per line,
# as "CLIENT OPTIONS", from "exportfs -v". Its layout is the path on a line of its
# own (or followed by the first client), then each client and its options in
# parentheses on indented lines; "<world>" is how it spells "*".
export_entries() {
	local line path="" rest out opts
	out=$(${NFS_PRIV[@]+"${NFS_PRIV[@]}"} exportfs -v 2>/dev/null || true)
	while IFS= read -r line; do
		[[ -n ${line//[[:space:]]/} ]] || continue
		if [[ $line == [[:space:]]* ]]; then
			rest=${line#"${line%%[![:space:]]*}"}
		else
			read -r path rest <<<"$line"
		fi
		[[ $path == "$SHARE" && -n ${rest:-} && $rest == *'('*')' ]] || continue
		opts=${rest#*(}
		printf '%s %s\n' "${rest%%(*}" "${opts%)}"
	done <<<"$out"
}

# _config_scan EXCLUDE -- every live export line of the files exportfs reads at
# boot (/etc/exports and /etc/exports.d/*.exports) except the file EXCLUDE, as
# "PATH CLIENT OPTIONS", one per client. A client written without options has
# none. A line with a path and no client at all is exported to everyone (exportfs
# warns and reads it as "*"), so it is a row for "*".
_config_scan() {
	local f line path spec client opts
	local -a specs
	for f in "$EXPORTS_MAIN" "$EXPORTS_DIR"/*.exports; do
		[[ -r $f && $f != "${1-}" ]] || continue
		while IFS= read -r line || [[ -n $line ]]; do
			line=${line%%#*}
			read -r path line <<<"$line"
			[[ -n $path ]] || continue
			# Split into words with read, not an unquoted $line: a "*" client
			# must not be expanded against the current directory.
			specs=()
			read -r -a specs <<<"$line"
			if ((${#specs[@]} == 0)); then specs=('*'); fi
			for spec in "${specs[@]}"; do
				client=${spec%%(*}
				opts=""
				[[ $spec != *'('* ]] || opts=${spec#*(}
				printf '%s %s %s\n' "${path%/}" "$client" "${opts%)}"
			done
		done <"$f"
	done
}

# config_entries -- what would be exported for SHARE after a restart: "CLIENT
# OPTIONS" for each client SHARE has in those files.
config_entries() {
	local path client opts
	while read -r path client opts; do
		[[ $path == "$SHARE" ]] && printf '%s %s\n' "$client" "$opts"
	done < <(_config_scan "")
	return 0
}

# foreign_live_exports -- every live export line in those files that is not this
# task's own file, for any path. Starting a stopped NFS server exports all of it.
foreign_live_exports() {
	_config_scan "$EXPORT_FILE"
}

# nfs_active_units -- the NFS and RPC services and sockets that are active now,
# and the mounts the NFS server itself uses (starting nfs-server pulls in more
# than the six everybody knows: nfsdcld, rpc-statd-notify, proc-fs-nfsd.mount
# ...), one per line. Setup writes this down before it starts anything; teardown
# stops what has appeared since. Mounts only by name: proc-fs-nfsd.mount and
# rpc_pipefs, which is run-rpc_pipefs.mount on Ubuntu 24.04 and
# var-lib-nfs-rpc_pipefs.mount elsewhere. A unit such as nfs-home.mount is
# somebody's data, never the server's.
# Fails (prints nothing) when systemctl cannot list the units: an empty list
# would read as "nothing was running" and get running services stopped later.
nfs_active_units() {
	local unit _rest out
	out=$(systemctl list-units --state=active --plain --no-legend --no-pager \
		'nfs*' 'rpc*' proc-fs-nfsd.mount run-rpc_pipefs.mount var-lib-nfs-rpc_pipefs.mount 2>/dev/null) || return 1
	while read -r unit _rest; do
		case $unit in
		*.service | *.socket | proc-fs-nfsd.mount | run-rpc_pipefs.mount | var-lib-nfs-rpc_pipefs.mount) printf '%s\n' "$unit" ;;
		esac
	done <<<"$out"
	return 0
}

# client_is_this_machine CLIENT -- 0 if CLIENT can only be this machine: a
# loopback address (alone, or in a network no shorter than /8, which is all of
# 127/8 and nothing else), or the name localhost. A wildcard, "<world>", a
# netgroup, any other address or a shorter prefix is wider than that.
client_is_this_machine() {
	case $1 in
	localhost | localhost.localdomain | ip6-localhost | ::1 | ::1/128) return 0 ;;
	esac
	[[ $1 =~ ^127(\.[0-9]{1,3}){3}(/([89]|[12][0-9]|3[0-2]))?$ ]]
}

# options_are_read_only OPTIONS -- 0 if the comma-separated OPTIONS do not let a
# client write or act as root on the share: no rw, no no_root_squash, no
# insecure. ("ro" is the default and need not be written.)
options_are_read_only() {
	local o
	local -a list
	IFS=, read -ra list <<<"$1"
	for o in ${list[@]+"${list[@]}"}; do
		case $o in
		rw | no_root_squash | insecure) return 1 ;;
		esac
	done
	return 0
}

# nfs_mounts_of_share -- the mount point of every NFS mount of SHARE from this
# machine, one per line (from mountinfo_rows, which does not touch the network,
# so it cannot hang on a mount whose server has gone).
nfs_mounts_of_share() {
	local _id point fstype source
	while read -r _id point fstype source; do
		case $fstype in nfs | nfs4) ;; *) continue ;; esac
		case $source in
		127.0.0.1:"$SHARE" | localhost:"$SHARE" | localhost.localdomain:"$SHARE") printf '%s\n' "$point" ;;
		esac
	done < <(mountinfo_rows)
	return 0
}

# foreign_config_files -- every exports file other than this task's own that has
# a line for SHARE: /etc/exports and the other drop-ins. Setup refuses to start
# while one exists with no record of an earlier run; teardown takes the lines out
# (strip_share_lines).
foreign_config_files() {
	local f
	for f in "$EXPORTS_MAIN" "$EXPORTS_DIR"/*.exports; do
		[[ -r $f && $f != "$EXPORT_FILE" ]] || continue
		if grep -Eq "^[[:space:]]*${SHARE}/?([[:space:]]|\$)" "$f"; then
			printf '%s\n' "$f"
		fi
	done
}

# mount_share -- mount SHARE from this machine on MNT over NFSv4 (version pinned so
# the answer does not depend on which versions the server is willing to offer),
# bounded so a wedged server cannot hang the caller. NFS_PRIV, if set, goes in
# front.
mount_share() {
	${NFS_PRIV[@]+"${NFS_PRIV[@]}"} timeout 30 mount -t nfs -o vers=4 "127.0.0.1:$SHARE" "$MNT"
}

# share_reads_ok -- 0 if the file the share carries reads back as it was written.
share_reads_ok() {
	[[ $(timeout 10 cat -- "$MNT/hello.txt" 2>/dev/null) == "$HELLO" ]]
}

# share_mounted_on_mnt -- 0 if MNT is an NFS mount of SHARE from this machine.
share_mounted_on_mnt() {
	local mounts
	mounts=$(nfs_mounts_of_share)
	[[ $'\n'$mounts$'\n' == *$'\n'"$MNT"$'\n'* ]]
}

# other_share_mounts -- the NFS mounts of SHARE from this machine that are not on MNT.
other_share_mounts() {
	local t
	while IFS= read -r t; do
		[[ -z $t || $t == "$MNT" ]] || printf '%s\n' "$t"
	done < <(nfs_mounts_of_share)
	return 0
}

# strip_share_lines FILE -- remove the lines that start with SHARE from FILE, by
# writing the rest to EXPORTS_NEW (in /etc, so on the same filesystem and the
# rename is atomic; same owner and mode as FILE) and renaming it over FILE. Setup
# refuses to start while any such line exists, so one found at teardown was added
# by the learner, and SHARE lives in this task's private llwl-exam- namespace. The
# caller has EXPORTS_NEW on the manifest. A line that continues onto the next
# one, or a FILE that is not a plain file, is not rewritten (returns 1).
strip_share_lines() {
	local file=$1 pat
	pat="^[[:space:]]*${SHARE}/?([[:space:]]|\$)"
	[[ -f $file && ! -L $file ]] || return 1
	if grep -E -- "$pat" "$file" | grep -q '\\$'; then
		return 1
	fi
	if ! { cp -p -- "$file" "$EXPORTS_NEW" && { grep -Ev -- "$pat" "$file" >"$EXPORTS_NEW" || [[ $? -eq 1 ]]; } && mv -f -- "$EXPORTS_NEW" "$file"; }; then
		rm -f -- "$EXPORTS_NEW"
		return 1
	fi
}
