#!/usr/bin/env bash
#
# LLWL lab 4 -- Bennett's answer.
#
#     sudo ./solutions/bennett.sh
#
# Read this after you are green, not before, and then argue with it.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../lib/common.sh
source "$HERE/../../lib/common.sh"

need_linux
need_root

BUILD=/srv/llwl-build
SHARE=/srv/llwl-share
EXPORT_FILE=/etc/exports.d/llwl-share.exports
IMAGE=llwl-node:lab4
NET=llwl-net

# --- The image: add the NFS client ------------------------------------------

# Mounting NFS needs mount.nfs, which nfs-common provides. Add it to the
# existing install line rather than a second RUN, so it is one layer.
if ! grep -q 'nfs-common' "$BUILD/Dockerfile"; then
	sed -i 's/iproute2 iputils-ping/iproute2 iputils-ping nfs-common/' "$BUILD/Dockerfile"
	grep -q 'nfs-common' "$BUILD/Dockerfile" || die "could not add nfs-common to $BUILD/Dockerfile"
fi
docker build --tag "$IMAGE" "$BUILD"

# --- The network and the nodes ----------------------------------------------

# No --subnet: Docker chooses. What it chose is the point of the lab.
docker network inspect "$NET" >/dev/null 2>&1 || docker network create "$NET"

for node in llwl-node1 llwl-node2; do
	if ! docker inspect "$node" >/dev/null 2>&1; then
		docker run --detach --name "$node" --network "$NET" \
			--label llwl.lab=4 \
			--cap-add SYS_ADMIN --security-opt apparmor=unconfined \
			"$IMAGE"
	fi
done

# --- The export: the subnet Docker gave us, found rather than assumed -------

subnet=$(docker network inspect "$NET" --format '{{(index .IPAM.Config 0).Subnet}}')
gateway=$(docker network inspect "$NET" --format '{{(index .IPAM.Config 0).Gateway}}')
[[ -n $subnet && -n $gateway ]] || die "docker did not report a subnet and gateway for $NET"

# Replace the line; do not append. A stale entry beside the right one is dead
# config next to live config.
cat >"$EXPORT_FILE" <<EXPORTS
# LLWL lab 4 -- the subnet docker assigned to $NET.
$SHARE $subnet(rw,sync,no_subtree_check)
EXPORTS

# The kernel's table is what judges a mount, not the file.
systemctl is-active --quiet nfs-server || systemctl enable --now nfs-server
exportfs -r

# --- The mounts -------------------------------------------------------------

# Version 4 only: under v3 the failure output recommends -o nolock, a wrong lead.
for node in llwl-node1 llwl-node2; do
	docker exec "$node" mkdir -p /mnt/share
	if ! docker exec "$node" mountpoint -q /mnt/share; then
		docker exec "$node" mount -t nfs -o vers=4 "$gateway:$SHARE" /mnt/share
	fi
done

info "lab 4 solved. Run ./check.sh as yourself."
