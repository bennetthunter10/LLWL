# shellcheck shell=bash
#
# Names and probes for exam task net-t02. Source this file, don't execute it.
# Setup, teardown and the checker agree on the names, and the checker and the
# teardown ask the same questions about what is exported and to whom.

SHARE=/srv/llwl-exam-share
EXPORTS_DIR=/etc/exports.d
EXPORT_FILE=$EXPORTS_DIR/llwl-exam-share.exports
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

# config_entries -- the same, read from the files exportfs reads at boot
# (/etc/exports and /etc/exports.d/*.exports): what would be exported after a
# restart. A client written without options is printed with none.
config_entries() {
	local f line path spec client opts
	for f in /etc/exports "$EXPORTS_DIR"/*.exports; do
		[[ -r $f ]] || continue
		while IFS= read -r line || [[ -n $line ]]; do
			line=${line%%#*}
			read -r path line <<<"$line"
			[[ -n $path && ${path%/} == "$SHARE" ]] || continue
			for spec in $line; do
				client=${spec%%(*}
				opts=""
				[[ $spec != *'('* ]] || opts=${spec#*(}
				printf '%s %s\n' "$client" "${opts%)}"
			done
		done <"$f"
	done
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
# machine, from /proc/self/mountinfo (which does not touch the network, so it
# cannot hang on a mount whose server has gone). One per line.
nfs_mounts_of_share() {
	local line left right point fstype source _rest
	while IFS= read -r line; do
		left=${line%% - *}
		right=${line#* - }
		read -r _ _ _ _ point _rest <<<"$left"
		read -r fstype source _rest <<<"$right"
		case $fstype in nfs | nfs4) ;; *) continue ;; esac
		case $source in
		127.0.0.1:"$SHARE" | localhost:"$SHARE" | localhost.localdomain:"$SHARE") printf '%s\n' "$point" ;;
		esac
	done </proc/self/mountinfo
	return 0
}

# foreign_config_files -- every exports file other than this task's own that has
# a line for SHARE: /etc/exports and the other drop-ins. The task never edits
# these; setup refuses to start while one exists and teardown names it.
foreign_config_files() {
	local f
	for f in /etc/exports "$EXPORTS_DIR"/*.exports; do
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
# writing the rest to a temporary copy (same owner and mode) in the same directory
# and renaming it over FILE. Setup refuses to start while any such line exists, so
# one found at teardown was added by the learner, and SHARE lives in this task's
# private llwl-exam- namespace. A line that continues onto the next one, or a FILE
# that is not a plain file, is not rewritten (returns 1).
strip_share_lines() {
	local file=$1 tmp pat
	pat="^[[:space:]]*${SHARE}/?([[:space:]]|\$)"
	[[ -f $file && ! -L $file ]] || return 1
	if grep -E -- "$pat" "$file" | grep -q '\\$'; then
		return 1
	fi
	tmp=$(mktemp -- "/etc/llwl-exam-exports.XXXXXX") || return 1
	if ! { cp -p -- "$file" "$tmp" && { grep -Ev -- "$pat" "$file" >"$tmp" || [[ $? -eq 1 ]]; } && mv -f -- "$tmp" "$file"; }; then
		rm -f -- "$tmp"
		return 1
	fi
}
