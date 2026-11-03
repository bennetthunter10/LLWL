#!/usr/bin/env bash
#
# LLWL lab 4 -- teardown
#
#     sudo ./teardown.sh
#
# Removes everything the lab owns and leaves the machine as it was. Same
# discipline as lab 3, and for the same reason: this removes things on a
# machine the learner cares about, on the word of a file on disk.
#
#   * The manifest is a file on disk, so it is input, not authority. It names
#     only paths (and notes); every path is checked against a list written into
#     this script before anything is deleted. "path /etc" and "path /" get a
#     refusal by name, not a deletion.
#   * The learner's containers and network are not in the manifest, because the
#     lab did not create them. They are found by asking docker, and only two
#     keys select anything: the label llwl.lab=4, or an EXACT name on a short
#     literal list. Never a prefix, never a pattern, and never docker's own
#     name= filter (which is a substring match).
#   * There is no `docker ... prune`, no `docker rmi` and no `exportfs -ua` in
#     this file. Prune deletes by the absence of a reason to keep, the inverse
#     of every allow-list here; `docker rmi ubuntu:24.04` would be the most
#     destructive line in this repository. An image carrying the lab's label is
#     REPORTED, with the command to remove it, and left.
#   * The account that owns the share is the learner. The lab never created it.
#     There is no code in this file that deletes an account, so that cannot
#     happen by accident; a manifest line that asks for it is refused.
#
# Docker objects are machine-local, not host-global, so nothing here can reach
# past the machine this runs on. That is a comfort, not a licence.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

LAB_STATE=/var/lib/llwl-labs
MANIFEST=$LAB_STATE/lab4.manifest

SHARE=/srv/llwl-share
BUILD=/srv/llwl-build
EXPORTS_DIR=/etc/exports.d
EXPORT_FILE=$EXPORTS_DIR/llwl-share.exports

LABEL=llwl.lab=4

# The only things this script is ever allowed to touch. Exact names, not
# patterns.
ALLOWED=(
	"$EXPORT_FILE"
	"$EXPORTS_DIR"
	"$SHARE"
	"$BUILD"
)
ALLOWED_CONTAINERS=(llwl-node1 llwl-node2)
ALLOWED_NETWORKS=(llwl-net)

need_linux
need_root

# Exact-match membership: in_list VALUE ITEM...
in_list() {
	local needle=$1 item
	shift
	for item in "$@"; do
		[[ $item == "$needle" ]] && return 0
	done
	return 1
}

# A path is deletable only if it is EXACTLY one of ALLOWED. Not a prefix match.
# The parent directory must not be a symlink; the last component may be one,
# and removing it removes the link.
is_allowed() {
	local p=$1 parent
	[[ $p == /* && $p != *..* ]] || return 1
	in_list "$p" "${ALLOWED[@]}" || return 1
	parent=$(dirname -- "$p")
	[[ $(readlink -f -- "$parent") == "$parent" ]]
}

# Is anything mounted at P or below it? Three-valued: 0 yes, 1 no, 2 could not
# look (findmnt failed or timed out -- a stale NFS mount can block it), which is
# not "no". Under timeout, as every mount probe is.
has_mount_at_or_below() {
	local p=$1 t mounts
	mounts=$(timeout 5 findmnt --raw --noheadings --output TARGET 2>/dev/null) || return 2
	while read -r t; do
		[[ $t == "$p" || $t == "$p"/* ]] && return 0
	done <<<"$mounts"
	return 1
}

# Anything this script was asked to do and could not. The manifest is kept if
# there is any, so a second run still knows what the lab owns.
failures=0
fail_step() {
	warn "$1"
	failures=$((failures + 1))
}

# Anything it was asked to touch and declined to. Refusing and carrying on is
# right, but the machine is then not in the state teardown promises, so each
# refusal is remembered and named again in the closing line, which says so and
# exits non-zero.
refused=()
refuse() {
	warn "$1"
	refused+=("${1#refusing to }")
}

paths=()

if [[ -f $MANIFEST ]]; then
	while read -r kind value; do
		# A blank line is normal: setup.sh emits one when /etc/exports.d was
		# already there and so was not claimed.
		[[ -z ${kind:-} || $kind == '#'* ]] && continue
		case $kind in
		path) paths+=("$value") ;;
		note) ;;
		# setup.sh writes no account, and the lab creates none. A line that
		# names one was written by hand, and is only ever refused.
		user) refuse "refusing to delete user ${value:-} -- this lab creates no accounts, and the one that owns the share is yours" ;;
		*) warn "ignoring unknown manifest entry: $kind ${value:-}" ;;
		esac
	done <"$MANIFEST"
else
	# PARTIAL-PLANT RECOVERY. setup.sh writes its manifest last, so a first
	# plant that dies half-way leaves state with no manifest, and the next
	# plant refuses to run over it. Recovery lives here: with no manifest, fall
	# back to the literal allow-list and clean what is there. /etc/exports.d is
	# not in this list, because with no record there is no telling whether the
	# lab made it or it was already yours.
	warn "no manifest at $MANIFEST -- falling back to the default lab 4 layout"
	paths=("$EXPORT_FILE" "$SHARE" "$BUILD")
	if [[ -d $EXPORTS_DIR ]]; then
		warn "NOTE: $EXPORTS_DIR left in place. With no manifest there is no record that this lab created it. If it is empty and yours to remove: sudo rmdir $EXPORTS_DIR"
	fi
fi

# ---------------------------------------------------------------------------
# 1. Docker. If docker is not installed the learner never got to it, and there
#    is nothing to remove. If it is installed and will not answer, that is
#    "could not look", not "nothing there": a failure, not a clean bill.
#
#    A container or network is selected if it carries the label OR its name is
#    exactly on the allow-list. The names come from listing everything and
#    comparing in the shell, never from docker's substring filter.
# ---------------------------------------------------------------------------

docker_ok=no
if command -v docker >/dev/null 2>&1; then
	docker_ok=yes
fi

# Lines of "ID NAME" on stdin; prints the IDs whose name is on the list given
# as arguments.
ids_with_allowed_name() {
	local id name
	while read -r id name; do
		[[ -n ${id:-} ]] || continue
		if in_list "${name:-}" "$@"; then printf '%s\n' "$id"; fi
	done
	return 0
}

if [[ $docker_ok == yes ]]; then
	have_lists=yes
	by_label_c=$(docker ps --all --no-trunc --quiet --filter "label=$LABEL" 2>/dev/null) || have_lists=no
	all_c=$(docker ps --all --no-trunc --format '{{.ID}} {{.Names}}' 2>/dev/null) || have_lists=no
	by_label_n=$(docker network ls --no-trunc --quiet --filter "label=$LABEL" 2>/dev/null) || have_lists=no
	all_n=$(docker network ls --no-trunc --format '{{.ID}} {{.Name}}' 2>/dev/null) || have_lists=no

	if [[ $have_lists == no ]]; then
		fail_step "docker is installed but will not answer, so containers and the network cannot be found. Try: sudo systemctl start docker   and run teardown.sh again."
	else
		# --- containers: the label, then the literal names ----------------
		cids=()
		while read -r id; do
			[[ -n $id ]] && cids+=("$id")
		done < <(
			{
				printf '%s\n' "$by_label_c"
				ids_with_allowed_name "${ALLOWED_CONTAINERS[@]}" <<<"$all_c"
			} | sort -u
		)
		for id in "${cids[@]}"; do
			[[ -n $id ]] || continue
			name=$(docker inspect --format '{{.Name}}' -- "$id" 2>/dev/null || true)
			info "removing container ${name#/} (${id:0:12})"
			# --volumes removes only the anonymous volumes of THIS container.
			docker rm --force --volumes -- "$id" >/dev/null || fail_step "could not remove container ${name#/} (${id:0:12})"
		done

		# --- network: the label, then the literal name --------------------
		nids=()
		while read -r id; do
			[[ -n $id ]] && nids+=("$id")
		done < <(
			{
				printf '%s\n' "$by_label_n"
				ids_with_allowed_name "${ALLOWED_NETWORKS[@]}" <<<"$all_n"
			} | sort -u
		)
		for id in "${nids[@]}"; do
			[[ -n $id ]] || continue
			name=$(docker network inspect --format '{{.Name}}' -- "$id" 2>/dev/null || true)
			# UNREACHABLE today: neither selection key (the label, the name
			# llwl-net) can pick docker's own bridge/host/none, and docker would
			# refuse to remove them anyway. Kept as defensive code so a future
			# edit to the allow-list cannot select them. Do not read it as
			# meaning those networks are selectable.
			if in_list "$name" bridge host none; then
				refuse "refusing to remove network $name -- it is one of docker's own"
				continue
			fi
			info "removing network $name (${id:0:12})"
			docker network rm -- "$id" >/dev/null || fail_step "could not remove network $name (${id:0:12}) -- is something still attached to it?"
		done
	fi
fi

# ---------------------------------------------------------------------------
# 2. The export. Only the lab's own share is un-exported, found by its literal
#    path in the kernel's table: the learner will have corrected the drop-in,
#    so what is exported is not what setup.sh wrote. Never `exportfs -ua`, which
#    would drop every export on the machine. Done before the drop-in and the
#    directory go, so nothing is left exporting a path that no longer exists.
# ---------------------------------------------------------------------------

unexport_failed=no
if command -v exportfs >/dev/null 2>&1; then
	if table=$(exportfs -s 2>/dev/null); then
		clients=()
		while read -r epath rest; do
			[[ $epath == "$SHARE" && -n ${rest:-} ]] || continue
			client=${rest%%(*}
			[[ $client == '<world>' ]] && client='*'
			[[ -n $client ]] && clients+=("$client")
		done <<<"$table"
		for client in "${clients[@]}"; do
			info "un-exporting $SHARE from $client"
			exportfs -u "$client:$SHARE" || {
				fail_step "could not un-export $SHARE from $client"
				unexport_failed=yes
			}
		done
	else
		fail_step "cannot read the export table (exportfs -s failed), so cannot tell whether $SHARE is still exported"
		unexport_failed=yes
	fi
fi

# ---------------------------------------------------------------------------
# 3. Paths, in reverse order, allow-list checked. Never through a mount.
#    /etc/exports.d is a shared directory: it is removed only if it is empty
#    (rmdir, never rm -r), because anything else in it is somebody's export.
# ---------------------------------------------------------------------------

for ((i = ${#paths[@]} - 1; i >= 0; i--)); do
	p=${paths[i]}
	if ! is_allowed "$p"; then
		refuse "refusing to delete $p -- not on this lab's allow-list"
		continue
	fi
	[[ -e $p || -L $p ]] || continue
	if [[ $unexport_failed == yes && ($p == "$SHARE" || $p == "$EXPORT_FILE") ]]; then
		fail_step "not deleting $p -- the share could not be un-exported"
		continue
	fi
	if [[ $p == "$EXPORTS_DIR" ]]; then
		# If the un-export failed, or the drop-in is still there for any
		# reason, that is already reported and the directory is not the
		# problem: skip it rather than blame our own file as somebody else's.
		if [[ $unexport_failed == yes || -e $EXPORT_FILE || -L $EXPORT_FILE ]]; then
			fail_step "leaving $p in place -- the lab's own drop-in is still in it"
			continue
		fi
		if [[ -L $p || ! -d $p ]]; then
			refuse "refusing to remove $p -- it is not a plain directory"
		elif rmdir -- "$p" 2>/dev/null; then
			info "removing $p"
		else
			refuse "refusing to remove $p -- it holds files this lab did not create: $(find "$p" -mindepth 1 -maxdepth 1 -printf '%f ' 2>/dev/null)"
		fi
		continue
	fi
	mount_state=0
	has_mount_at_or_below "$p" || mount_state=$?
	if ((mount_state == 2)); then
		fail_step "cannot tell whether anything is mounted at $p -- not deleting it"
		continue
	elif ((mount_state == 0)); then
		fail_step "not deleting $p -- a filesystem is mounted at or below it"
		continue
	fi
	info "removing $p"
	rm -rf --one-file-system -- "$p"
done

# ---------------------------------------------------------------------------
# 4. Images. Reported, never removed. The label says the learner built it; it
#    does not say nothing else uses it.
# ---------------------------------------------------------------------------

if [[ $docker_ok == yes ]]; then
	# The ID, not repo:tag: a dangling image prints as <none>:<none>, which is
	# not a command anyone can paste.
	# Measured: the default listing does not show untagged (dangling) images,
	# so they are asked for separately and the two lists merged by ID.
	if tagged=$(docker images --filter "label=$LABEL" --format '{{.ID}} {{.Repository}}:{{.Tag}}' 2>/dev/null) &&
		untagged=$(docker images --filter dangling=true --filter "label=$LABEL" --format '{{.ID}} {{.Repository}}:{{.Tag}}' 2>/dev/null); then
		images=$(printf '%s\n%s\n' "$tagged" "$untagged" | sed '/^$/d' | sort -u)
		if [[ -n $images ]]; then
			warn ""
			warn "Left in place (this script never removes images). Images carrying $LABEL:"
			while read -r img_id img_name; do
				warn "  - $img_name    remove it yourself with: sudo docker rmi $img_id"
			done <<<"$images"
		fi
	else
		fail_step "could not list images to report any carrying $LABEL"
	fi
fi

# ---------------------------------------------------------------------------
# 5. Lab bookkeeping. The manifest stays if something above could not be done,
#    so that running this again knows what is still the lab's.
# ---------------------------------------------------------------------------

if ((failures > 0)); then
	warn "$failures step(s) did not finish; the manifest is kept. Fix the cause and run teardown.sh again."
	exit 1
fi
rm -f "$MANIFEST"
[[ -d $LAB_STATE ]] && rmdir --ignore-fail-on-non-empty "$LAB_STATE"

# Refusals do not keep the manifest, but they do mean this is not the clean
# machine the script promises, so it says what was left and why.
if ((${#refused[@]} > 0)); then
	warn ""
	warn "Lab 4 removed everything it owns, but declined ${#refused[@]} request(s) and left what they named exactly as it was:"
	for r in "${refused[@]}"; do warn "  - $r"; done
	warn "Each is something this lab does not own. If one of them is yours to remove, do it by hand; this script will not."
	exit 1
fi

cat <<'DONE'

Lab 4 removed.

  Verify nothing else survived:

      sudo docker ps --all; sudo docker network ls; sudo exportfs -s
      ls -d /srv/llwl-share /srv/llwl-build /etc/exports.d/llwl-share.exports 2>/dev/null

  Your own account and any image you built are untouched.

Re-plant any time with: sudo ./setup.sh

DONE
