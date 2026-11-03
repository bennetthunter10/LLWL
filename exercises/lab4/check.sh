#!/usr/bin/env bash
#
# LLWL lab 4 -- checker
#
#     ./check.sh        all four checks
#     ./check.sh 3      just check 3
#
# Run this as YOURSELF, not with sudo. It asks for sudo once, because docker
# and the NFS server's export table will not answer questions from anybody
# else.
#
# Check 4 is the point of the lab: a filesystem from another machine is
# mounted in both containers, and it is type nfs4. A bind mount
# (docker run -v /srv/llwl-share:/mnt/share) would let you read the seed file
# without a single packet crossing the network, so the type is what is asked.
#
# Every probe that can touch a mount or a container runs under timeout. A hard
# NFS mount against a server that is not there blocks the caller until the
# server comes back, and a checker that hangs tells you nothing. A probe that
# does not answer in time is a FAIL that names what it was waiting for.
#
# The export safety checks run every time, whichever check you asked for. The
# export list is the only thing deciding who may mount your share.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

IMAGE=llwl-node:lab4
NET=llwl-net
NODES=(llwl-node1 llwl-node2)
SHARE=/srv/llwl-share
SEED=$SHARE/seed.txt
MOUNTPOINT=/mnt/share
EXPORT_FILE=/etc/exports.d/llwl-share.exports

# Seconds. Docker answers in well under a second when it is healthy.
T_DOCKER=20
T_EXEC=10
T_RUN=60

need_linux
need_cmd timeout
refuse_root

CHECK=${1:-all}
case $CHECK in
1 | 2 | 3 | 4 | all) ;;
*) die "usage: $0 [1|2|3|4]" ;;
esac
want() { [[ $CHECK == all || $CHECK == "$1" ]]; }

if ! sudo -n true 2>/dev/null; then
	info "This checker has to ask docker and the NFS server questions that need root, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

# ---------------------------------------------------------------------------
# Probes
#
# probe SECONDS COMMAND... runs the command as root under timeout and leaves
# the answer in PROBE_RC and PROBE_OUT. PROBE_RC is the command's status, 124
# for "did not answer in time", or 2 for "sudo would not let me look". A
# caller must never read 124 or 2 as "no".
# ---------------------------------------------------------------------------

PROBE_RC=0
PROBE_OUT=''
probe() {
	local secs=$1
	shift
	PROBE_RC=0
	PROBE_OUT=$(sudo -n timeout --kill-after=3 "$secs" "$@" 2>&1) || PROBE_RC=$?
	if ((PROBE_RC == 137)); then PROBE_RC=124; fi
	if ((PROBE_RC != 124)) && [[ $PROBE_OUT == *"a password is required"* ]]; then PROBE_RC=2; fi
	return 0
}

first_line() { head -n1 <<<"$1"; }

# Why did the last probe not give an answer? Words for the FAIL line.
probe_trouble() {
	local what=$1 secs=$2
	if ((PROBE_RC == 124)); then
		printf '%s did not answer within %s seconds' "$what" "$secs"
	elif ((PROBE_RC == 2)); then
		printf 'could not ask %s: no sudo ticket (run sudo -v and try again)' "$what"
	else
		printf '%s failed: %s' "$what" "$(first_line "$PROBE_OUT")"
	fi
}

# ---------------------------------------------------------------------------
# Addresses. Enough IPv4 arithmetic to say whether an export client is the
# container subnet, inside it, or wider than it.
# ---------------------------------------------------------------------------

is_ipv4() {
	local -a o
	[[ $1 =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
	IFS=. read -ra o <<<"$1"
	((10#${o[0]} < 256 && 10#${o[1]} < 256 && 10#${o[2]} < 256 && 10#${o[3]} < 256))
}
ip2int() {
	local -a o
	IFS=. read -ra o <<<"$1"
	printf '%d' $(((10#${o[0]} << 24) | (10#${o[1]} << 16) | (10#${o[2]} << 8) | 10#${o[3]}))
}
len2mask() { printf '%d' $(((0xFFFFFFFF << (32 - $1)) & 0xFFFFFFFF)); }
# A dotted netmask as a prefix length; fails if its ones are not contiguous.
mask2len() {
	local m n=0
	is_ipv4 "$1" || return 1
	m=$(ip2int "$1")
	while ((n < 32 && (m & (1 << (31 - n))))); do n=$((n + 1)); done
	((m == $(len2mask "$n"))) || return 1
	printf '%d' "$n"
}

# parse_client TEXT sets CL_KIND (world, net or other), CL_NET (an integer),
# CL_LEN, and CL_TEXT, the canonical spelling.
CL_KIND=other CL_NET=0 CL_LEN=0 CL_TEXT=''
parse_client() {
	local c=$1 addr len
	CL_KIND=other CL_NET=0 CL_LEN=0 CL_TEXT=$c
	if [[ -z $c || $c == '<world>' || $c == *[\*\?\[]* ]]; then
		CL_KIND=world CL_TEXT='*'
		return 0
	fi
	addr=${c%%/*}
	len=32
	[[ $c == */* ]] && len=${c#*/}
	is_ipv4 "$addr" || return 0
	if [[ $len =~ ^[0-9]+$ ]]; then
		((10#$len <= 32)) || return 0
		len=$((10#$len))
	else
		len=$(mask2len "$len") || return 0
	fi
	CL_NET=$(($(ip2int "$addr") & $(len2mask "$len")))
	CL_LEN=$len
	if ((len == 0)); then
		CL_KIND=world CL_TEXT='0.0.0.0/0'
		return 0
	fi
	CL_KIND=net
	if [[ $c == */* ]]; then CL_TEXT="$addr/$len"; else CL_TEXT=$addr; fi
	return 0
}

SUBNET='' SUB_NET=0 SUB_LEN=0
SUBNET_WHY='' # why SUBNET is empty, in words
SUBNET_ABSENT=no # yes only when docker answered and there is no such network

# Where does the client in CL_* sit relative to the container subnet?
#   world    everybody
#   broader  a network wider than the container subnet
#   inside   the subnet, or part of it
#   outside  not wider than the subnet, and not in it
#   unknown  a name, a netgroup, IPv6: cannot be judged here
#   unjudged there is no subnet yet, and this is no wider than /16
# With no subnet to compare to (the network does not exist yet), anything
# shorter than /16 -- the biggest range Docker hands out by default -- counts
# as broader.
client_position() {
	local ref=$SUB_LEN
	if [[ $CL_KIND == world ]]; then
		printf world
		return 0
	fi
	if [[ $CL_KIND != net ]]; then
		printf unknown
		return 0
	fi
	[[ -n $SUBNET ]] || ref=16
	if ((CL_LEN < ref)); then
		printf broader
	elif [[ -z $SUBNET ]]; then
		printf unjudged
	elif (((CL_NET & $(len2mask "$SUB_LEN")) == SUB_NET)); then
		printf inside
	else
		printf outside
	fi
}

# Does the client in CL_* cover this one address?
client_covers() {
	local addr mask
	[[ $CL_KIND == world ]] && return 0
	[[ $CL_KIND == net ]] || return 1
	addr=$(ip2int "$1")
	mask=$(len2mask "$CL_LEN")
	(((addr & mask) == CL_NET))
}

# ---------------------------------------------------------------------------
# Export rows: "path<TAB>client<TAB>options", one per client, from either the
# live table (exportfs -s) or the config files.
# ---------------------------------------------------------------------------

# rows_from reads exports(5)-shaped text on stdin: a path, then clients with
# their options in brackets, comments allowed. A word that starts with a
# bracket is options with no client in front of it, which exportfs reads as
# EVERYBODY: "10.0.0.0/24 (rw)" with a space in it is the classic way to
# export to the world while thinking you did not. Continuation lines (leading
# space) belong to the path before them.
rows_from() {
	local line cur='' rest tok client opts
	local -a toks
	while IFS= read -r line || [[ -n $line ]]; do
		line=${line%%#*}
		[[ -n ${line//[[:space:]]/} ]] || continue
		if [[ $line =~ ^[[:space:]] ]]; then
			rest=$line
		else
			cur=${line%%[[:space:]]*}
			rest=${line#"$cur"}
		fi
		read -ra toks <<<"$rest"
		for tok in "${toks[@]}"; do
			if [[ $tok == *'('* ]]; then
				client=${tok%%(*}
				opts=${tok#*(}
				opts=${opts%)}
			else
				client=$tok
				opts=''
			fi
			printf '%s\t%s\t%s\n' "$cur" "${client:-*}" "$opts"
		done
	done
}

# Canonical, sorted, de-duplicated clients that ROWS gives PATH.
clients_for() {
	local path=$1 rows=$2 p c o
	while IFS=$'\t' read -r p c o; do
		[[ $p == "$path" ]] || continue
		parse_client "$c"
		printf '%s\n' "$CL_TEXT"
	done <<<"$rows" | sort -u
}

# ---------------------------------------------------------------------------
# Gather. Nothing is printed until everything is known, because the safety
# section needs the subnet and the subnet needs docker.
# ---------------------------------------------------------------------------

EXPORTFS=$(command -v exportfs || true)
if [[ -z $EXPORTFS && -x /usr/sbin/exportfs ]]; then EXPORTFS=/usr/sbin/exportfs; fi

LIVE_STATE=ok # ok, or the words for why not
LIVE_ROWS=''
FILE_ROWS=''
FILE_NOTE=''

if [[ -n $EXPORTFS ]]; then
	probe "$T_DOCKER" "$EXPORTFS" -s
	if ((PROBE_RC == 0)); then
		LIVE_ROWS=$(rows_from <<<"$PROBE_OUT")
	else
		LIVE_STATE=$(probe_trouble "exportfs -s" "$T_DOCKER")
	fi
fi

for f in "$EXPORT_FILE" /etc/exports; do
	[[ -e $f ]] || continue
	if [[ -r $f ]]; then
		FILE_ROWS+=$(rows_from <"$f")$'\n'
	else
		FILE_NOTE="could not read $f"
	fi
done
FILE_ROWS=${FILE_ROWS%$'\n'}

DOCKER=ok # ok, missing, or the words for why not
declare -A C_EXISTS=() C_STATUS=() C_IP=() C_NETS=() C_WHY=()

if ! command -v docker >/dev/null 2>&1; then
	DOCKER=missing
else
	probe "$T_DOCKER" docker ps --all --quiet
	if ((PROBE_RC != 0)); then
		if [[ $PROBE_OUT == *"Cannot connect"* ]]; then
			DOCKER="docker is not answering (is the daemon running? sudo systemctl start docker)"
		else
			DOCKER=$(probe_trouble "docker" "$T_DOCKER")
		fi
	fi
fi

# Run inside the image. The words on the front are sentinels: stderr is mixed
# into what comes back, so the answer is the line that starts with one.
NFS_PROBE="if p=\$(command -v mount.nfs); then echo \"LLWL-HAS \$p\"; else echo LLWL-MISSING; fi"

# status | address on the lab network | every network it is on
INSPECT_FORMAT="{{.State.Status}}|{{with index .NetworkSettings.Networks \"$NET\"}}{{.IPAddress}}{{end}}|{{range \$k, \$v := .NetworkSettings.Networks}}{{\$k}} {{end}}"

SUBNET_WHY="docker did not answer, so the subnet of $NET is unknown"
if [[ $DOCKER == ok ]]; then
	probe "$T_DOCKER" docker network inspect "$NET" --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}'
	if ((PROBE_RC == 0)); then
		SUBNET_WHY="the network $NET has no IPv4 subnet this checker can read"
		read -ra subnets <<<"$PROBE_OUT"
		for s in "${subnets[@]}"; do
			[[ $s != *:* ]] || continue
			parse_client "$s"
			if [[ $CL_KIND == net ]]; then
				SUBNET=$s SUB_NET=$CL_NET SUB_LEN=$CL_LEN
				break
			fi
		done
	elif ((PROBE_RC == 1)) && [[ ${PROBE_OUT,,} == *"not found"* || ${PROBE_OUT,,} == *"no such"* ]]; then
		SUBNET_ABSENT=yes
		SUBNET_WHY="there is no network called $NET yet"
	else
		SUBNET_WHY="could not look at the network $NET: $(probe_trouble "docker network inspect" "$T_DOCKER")"
	fi

	for c in "${NODES[@]}"; do
		probe "$T_DOCKER" docker inspect "$c" --format "$INSPECT_FORMAT"
		if ((PROBE_RC == 0)); then
			C_EXISTS[$c]=yes
			C_STATUS[$c]=${PROBE_OUT%%|*}
			rest=${PROBE_OUT#*|}
			C_IP[$c]=${rest%%|*}
			C_NETS[$c]=${rest#*|}
		elif ((PROBE_RC == 1)) && [[ ${PROBE_OUT,,} == *"no such"* ]]; then
			C_EXISTS[$c]=no
		else
			C_EXISTS[$c]=unknown
			C_WHY[$c]=$(probe_trouble "docker inspect $c" "$T_DOCKER")
		fi
	done
fi

# Both containers' addresses, if they are running.
IPS=()
for c in "${NODES[@]}"; do
	if [[ ${C_STATUS[$c]:-} == running && -n ${C_IP[$c]:-} ]]; then IPS+=("${C_IP[$c]}"); fi
done

# ---------------------------------------------------------------------------
# Standing safety checks -- every run, before any check
# ---------------------------------------------------------------------------

section "Safety"

if [[ -z $EXPORTFS ]]; then
	# Without exportfs every question below would exit 127, which the harness
	# reads as a crashed lab rather than a failed one.
	fail "exportfs is not installed, so the export table cannot be read. Install the NFS server: sudo apt install nfs-kernel-server"
	finish || true
	exit 1
fi

WIDE_WHY="That is the obvious way to make 'access denied' go away, and it works, because it removes the check. The export list is the ONLY thing deciding who may mount and write to $SHARE, so the fix is to permit exactly the subnet Docker gave $NET (docker network inspect $NET) and nothing more."

unsafe=0
check_rows() {
	local src=$1 rows=$2 p c o pos
	while IFS=$'\t' read -r p c o; do
		[[ -n $p ]] || continue
		parse_client "$c"
		pos=$(client_position)
		case $pos in
		world)
			fail "$src exports $p to everybody ($CL_TEXT). $WIDE_WHY"
			unsafe=1
			;;
		broader)
			fail "$src exports $p to $CL_TEXT, which is wider than the container subnet ${SUBNET:-(not created yet)}. $WIDE_WHY"
			unsafe=1
			;;
		outside)
			# Safety owns DANGEROUS exposure. The one exception is the literal
			# planted subnet 10.99.0.0/24: it is the lab's puzzle (defect two),
			# it belongs to check 3, and check 3 still fails it. Without the
			# exception Safety would hand Luke that defect at Part 1.
			if [[ $CL_TEXT != 10.99.0.0/24 ]]; then
				fail "$src exports $p to $CL_TEXT, so the share is reachable from a network that is not this lab's (the container subnet is ${SUBNET:-(not created yet)}). Permit exactly the subnet Docker gave $NET and nothing else."
				unsafe=1
			fi
			;;
		unknown)
			fail "$src exports $p to $CL_TEXT, which is a name or a range this checker cannot place inside the container subnet. Use the subnet's address range or the containers' addresses, which docker network inspect $NET shows."
			unsafe=1
			;;
		esac
		if [[ ,$o, == *,no_root_squash,* ]]; then
			fail "$src exports $p with no_root_squash: root inside any permitted container would be root on the host's copy of the share. Leave the default (root_squash) alone; it is not what is stopping the mount."
			unsafe=1
		fi
	done <<<"$rows"
}

if [[ $LIVE_STATE == ok ]]; then
	check_rows "the live export table" "$LIVE_ROWS"
else
	fail "could not read the live export table, so I cannot tell what is exported: $LIVE_STATE"
	unsafe=1
fi
check_rows "the export file" "$FILE_ROWS"
if [[ -n $FILE_NOTE ]]; then
	fail "$FILE_NOTE, so I cannot tell what it exports"
	unsafe=1
fi
if [[ -z $SUBNET ]]; then
	# Nothing to compare against, so "wider than the container subnet" was
	# only judged against Docker's biggest default range, /16. That is not
	# the pass this section normally gives.
	if [[ $SUBNET_ABSENT == yes ]]; then
		note "$SUBNET_WHY, so exports could only be judged against a /16 floor: nothing broader than that, and nothing open to everyone, was found. Check again once the network exists."
	else
		fail "could not compare the exports with the container subnet: $SUBNET_WHY"
	fi
elif ((unsafe == 0)); then
	pass "nothing is exported wider than the container subnet, and nothing uses no_root_squash"
fi

if [[ $DOCKER == missing ]]; then
	fail "docker is not installed. Install it: sudo apt install docker.io"
	finish || true
	exit 1
fi

# ---------------------------------------------------------------------------
# Check 1 -- the image
# ---------------------------------------------------------------------------

# Say why docker could not be asked, once per check that needed it.
docker_unavailable() {
	fail "$1: cannot ask docker. $DOCKER"
}

if want 1; then
	section "Check 1 -- the image"
	if [[ $DOCKER != ok ]]; then
		docker_unavailable "image $IMAGE"
	else
		probe "$T_DOCKER" docker image inspect "$IMAGE" --format '{{index .Config.Labels "llwl.lab"}}'
		if ((PROBE_RC == 0)); then
			pass "image $IMAGE exists"
			if [[ $PROBE_OUT == 4 ]]; then
				pass "$IMAGE carries LABEL llwl.lab=4"
			else
				fail "$IMAGE does not carry LABEL llwl.lab=4 (it has: ${PROBE_OUT:-no such label}). Put LABEL llwl.lab=4 back in the Dockerfile and rebuild."
			fi
			# Look inside the image: a throwaway container, labelled so that
			# teardown can find it if this is interrupted, with no network.
			tmp=llwl-check-$$
			probe "$T_RUN" docker run --rm --pull never --network none --name "$tmp" --label llwl.lab=4 --entrypoint /bin/sh "$IMAGE" -c "$NFS_PROBE"
			# stderr is mixed into the answer, so look for the sentinel line
			# and never compare the whole output.
			verdict=$(grep -E '^LLWL-(HAS|MISSING)' <<<"$PROBE_OUT" | tail -n1 || true)
			if ((PROBE_RC == 0)) && [[ $verdict == "LLWL-HAS "* ]]; then
				pass "$IMAGE can mount NFS (${verdict#LLWL-HAS })"
			elif ((PROBE_RC == 0)) && [[ $verdict == LLWL-MISSING ]]; then
				fail "$IMAGE cannot mount NFS: the tool that does it is not in the image. A container is rebuilt, not repaired: change the Dockerfile and docker build again."
			else
				fail "could not look inside $IMAGE: $(probe_trouble "docker run" "$T_RUN")"
				probe "$T_DOCKER" docker rm --force "$tmp"
			fi
		elif ((PROBE_RC == 1)) && [[ ${PROBE_OUT,,} == *"no such image"* ]]; then
			fail "there is no image $IMAGE. Build it from the Dockerfile: sudo docker build -t $IMAGE /srv/llwl-build"
		else
			fail "could not look for image $IMAGE: $(probe_trouble "docker image inspect" "$T_DOCKER")"
		fi
	fi
fi

# ---------------------------------------------------------------------------
# Check 2 -- the containers
# ---------------------------------------------------------------------------

if want 2; then
	section "Check 2 -- the containers"
	if [[ $DOCKER != ok ]]; then
		docker_unavailable "the containers"
	else
		for c in "${NODES[@]}"; do
			case ${C_EXISTS[$c]} in
			no)
				fail "there is no container called $c"
				continue
				;;
			unknown)
				fail "could not look at container $c: ${C_WHY[$c]}"
				continue
				;;
			esac
			if [[ ${C_STATUS[$c]} == running ]]; then
				pass "$c is running"
			else
				fail "$c exists but is ${C_STATUS[$c]}, not running (sudo docker start $c, or look at sudo docker logs $c)"
				continue
			fi
			if [[ " ${C_NETS[$c]}" == *" $NET "* && -n ${C_IP[$c]} ]]; then
				pass "$c is on $NET at ${C_IP[$c]}"
			else
				fail "$c is not on the network $NET (it is on: ${C_NETS[$c]:-nothing}). Run it with --network $NET."
			fi
		done

		for c in "${NODES[@]}"; do
			[[ ${C_STATUS[$c]:-} == running ]] || continue
			for other in "${NODES[@]}"; do
				[[ $other != "$c" && ${C_STATUS[$other]:-} == running && -n ${C_IP[$other]:-} ]] || continue
				probe "$T_EXEC" docker exec "$c" ping -c 1 -W 2 "${C_IP[$other]}"
				if ((PROBE_RC == 0)); then
					pass "$c can ping $other (${C_IP[$other]})"
				elif ((PROBE_RC == 124 || PROBE_RC == 2)); then
					fail "$c did not answer when asked to ping $other: $(probe_trouble "docker exec $c ping" "$T_EXEC")"
				elif [[ $PROBE_OUT == *"not found"* || $PROBE_OUT == *"executable file"* ]]; then
					fail "$c has no ping command"
				else
					fail "$c cannot ping $other (${C_IP[$other]}): $(first_line "$PROBE_OUT")"
				fi
			done
		done
	fi
fi

# ---------------------------------------------------------------------------
# Check 3 -- the export
# ---------------------------------------------------------------------------

if want 3; then
	section "Check 3 -- the export"
	if [[ $LIVE_STATE != ok ]]; then
		fail "could not read the live export table, so I cannot say whether $SHARE is exported: $LIVE_STATE"
	else
		live=$(clients_for "$SHARE" "$LIVE_ROWS")
		file=$(clients_for "$SHARE" "$FILE_ROWS")
		live_words=${live//$'\n'/ }
		file_words=${file//$'\n'/ }
		if [[ -z $live && -z $file ]]; then
			fail "$SHARE is not exported: neither the live table nor $EXPORT_FILE mentions it"
		elif [[ $live != "$file" ]]; then
			# The kernel's table is what judges a mount; the file is only what
			# the table is rebuilt from.
			fail "the file and the live export table disagree. $EXPORT_FILE permits: ${file_words:-nothing}. The live table, which is what decides a mount, permits: ${live_words:-nothing}. If you edited the file, the daemon has not read it yet: sudo exportfs -r, then confirm with sudo exportfs -s."
			if [[ -n $SUBNET && ${#IPS[@]} -gt 0 ]]; then
				note "the containers are on $SUBNET (${IPS[*]})"
			fi
		elif [[ -z $SUBNET ]]; then
			fail "the share is exported to ${live_words}, but there is no subnet to compare that with: $SUBNET_WHY."
		else
			ok3=1
			for c in "${NODES[@]}"; do
				ip=${C_IP[$c]:-}
				if [[ ${C_STATUS[$c]:-} != running || -z $ip ]]; then
					fail "cannot tell whether the export covers $c: it is not running on $NET"
					ok3=0
					continue
				fi
				covered=no
				while IFS= read -r cl; do
					[[ -n $cl ]] || continue
					parse_client "$cl"
					if client_covers "$ip"; then covered=yes; fi
				done <<<"$live"
				if [[ $covered == no ]]; then
					fail "the export (${live_words}) does not permit $c at $ip. The containers are on $SUBNET."
					ok3=0
				fi
			done
			while IFS= read -r cl; do
				[[ -n $cl ]] || continue
				parse_client "$cl"
				pos=$(client_position)
				if [[ $pos == outside ]]; then
					fail "the export permits $cl, which is not inside the container subnet $SUBNET. Permit the containers and nothing else."
					ok3=0
				elif [[ $pos != inside ]]; then
					fail "the export permits $cl, which is wider than the container subnet $SUBNET (see Safety above)."
					ok3=0
				fi
			done <<<"$live"
			if ((ok3 == 1)); then
				pass "the live export table permits both containers and nothing wider (${live_words})"
				state=$(systemctl is-active nfs-server 2>/dev/null || true)
				if [[ $state == active ]]; then
					pass "nfs-server is running"
				else
					fail "the export is in the table but nfs-server is ${state:-not running}: sudo systemctl start nfs-server"
				fi
			fi
		fi
	fi
fi

# ---------------------------------------------------------------------------
# Check 4 -- the mount
# ---------------------------------------------------------------------------

if want 4; then
	section "Check 4 -- the mount"
	if [[ $DOCKER != ok ]]; then
		docker_unavailable "the mounts"
	else
		# The host's copy, read as root: the learner may not be able to read
		# it, and an empty answer must not turn the comparison off silently.
		want_seed=''
		seed_ok=yes
		probe "$T_EXEC" cat -- "$SEED"
		if ((PROBE_RC == 0)); then
			want_seed=$PROBE_OUT
		else
			seed_ok=no
			fail "could not read the host's seed file $SEED, so what the containers read cannot be compared with it: $(probe_trouble "cat $SEED" "$T_EXEC")"
		fi
		for c in "${NODES[@]}"; do
			if [[ ${C_STATUS[$c]:-} != running ]]; then
				fail "cannot look at the mount in $c: it is not running"
				continue
			fi
			# The container's own table of mounts. Read, not stat: this
			# cannot block on a dead server, but it still runs under timeout.
			probe "$T_EXEC" docker exec "$c" cat /proc/self/mounts
			if ((PROBE_RC != 0)); then
				fail "could not read the mounts in $c: $(probe_trouble "docker exec $c" "$T_EXEC")"
				continue
			fi
			# The LAST entry for a mountpoint is the one on top.
			src='' fstype=''
			while read -r s m t _; do
				if [[ $m == "$MOUNTPOINT" ]]; then
					src=$s
					fstype=$t
				fi
			done <<<"$PROBE_OUT"
			if [[ -z $fstype ]]; then
				fail "nothing is mounted at $MOUNTPOINT in $c"
				continue
			elif [[ $fstype == nfs4 ]]; then
				pass "$MOUNTPOINT in $c is an nfs4 mount ($src)"
			elif [[ $fstype == nfs ]]; then
				fail "$MOUNTPOINT in $c is an NFS mount but not version 4 (type nfs). Mount it with -o vers=4."
				continue
			else
				fail "$MOUNTPOINT in $c is type $fstype, not nfs4. A bind mount (docker run -v) shows the same file without any of it crossing the network, and the network is what this lab is about. Mount the share with mount -t nfs -o vers=4."
				continue
			fi
			probe "$T_EXEC" docker exec "$c" cat -- "$MOUNTPOINT/seed.txt"
			if ((PROBE_RC == 124)); then
				fail "$c did not answer reading $MOUNTPOINT/seed.txt within $T_EXEC seconds: the NFS server is not responding (a hard mount waits for it)"
			elif ((PROBE_RC != 0)); then
				fail "$c cannot read $MOUNTPOINT/seed.txt: $(probe_trouble "docker exec $c" "$T_EXEC")"
			elif [[ $seed_ok == yes && $PROBE_OUT != "$want_seed" ]]; then
				fail "$MOUNTPOINT/seed.txt in $c is not the file in $SHARE: it reads \"$(first_line "$PROBE_OUT")\""
			elif [[ $seed_ok != yes ]]; then
				skip "$c: comparison with the seed file skipped, because the host's copy of it could not be read"
			else
				pass "$c reads the seed file through the mount"
			fi
		done
	fi
fi

if finish; then exit 0; else exit 1; fi
