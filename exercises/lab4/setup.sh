#!/usr/bin/env bash
#
# LLWL lab 4 -- setup
#
# Plants the start of a small container cluster: a directory to be shared, an
# NFS export for it that permits the wrong network, and a Dockerfile for the
# image the two nodes will be built from, with a tool missing from it.
#
#     sudo ./setup.sh
#
# Same two promises as the labs before it:
#   1. It only ever CREATES new paths. It never modifies anything the lab
#      did not create, and it never touches /etc/exports.
#   2. Everything is recorded in /var/lib/llwl-labs/lab4.manifest and removed
#      completely by ./teardown.sh
#
# It installs nothing, so docker.io and nfs-kernel-server may not be on the
# machine yet: the README has you install them. For the same reason it does
# not activate the export and does not start nfs-server. When you install and
# start the server yourself, it reads the export planted here, and your first
# mount attempt is refused by a live server instead of finding nobody home.
#
# Idempotent, and unlike lab 3 a re-run DOES overwrite what you edited. Lab 3
# left a solved machine alone because the learner built the LVM stack there
# and it was theirs. Here the Dockerfile is a COPY, in a directory this lab
# owns, and the export is a file this lab owns: neither is the learner's work
# product, only the place where they fixed a defect. So a re-run puts both
# defects back (the reference Dockerfile over the edited one, the export back
# to the wrong network), and ./check.sh goes red again. Containers, networks
# and images you built are not touched. To start from the bare machine, run
# ./teardown.sh first.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../lib/common.sh
source "$HERE/../lib/common.sh"

SHARE=/srv/llwl-share
SEED=$SHARE/seed.txt
BUILD=/srv/llwl-build
DOCKERFILE=$BUILD/Dockerfile
REFERENCE=$HERE/node/Dockerfile
EXPORTS_DIR=/etc/exports.d
EXPORT_FILE=$EXPORTS_DIR/llwl-share.exports
# Docker allocates networks from 172.17.0.0/16 upward, so this can never
# match one by accident. It is wrong on purpose.
WRONG_SUBNET=10.99.0.0/24
NET=llwl-net

LAB_STATE=/var/lib/llwl-labs
MANIFEST=$LAB_STATE/lab4.manifest

need_linux
need_root
need_cmd getent
if [[ ! -f $REFERENCE ]]; then
	die "the reference Dockerfile is missing: $REFERENCE"
fi

# The share belongs to whoever ran sudo: the learner. The lab creates no
# account and teardown deletes none. Without a SUDO_USER there is nobody to
# give it to, and handing it to root would defeat Part 5.
OWNER=${SUDO_USER:-}
if [[ -z $OWNER || $OWNER == root ]]; then
	die "run this with sudo from your own account (sudo ./setup.sh), not as root directly: the shared directory is created owned by you."
fi
getent passwd "$OWNER" >/dev/null || die "cannot find the account $OWNER (from SUDO_USER) in the passwd database"
OWNER_GROUP=$(id -gn -- "$OWNER")

# ---------------------------------------------------------------------------
# 0. What here is already somebody else's? Decided before anything is created,
#    and before the manifest below is rewritten. Every die is above the first
#    mkdir.
#
#    Same claim-before-destroy idea as labs 2 and 3: the manifest from an
#    earlier plant is what says the lab made a thing, and anything that exists
#    without that claim is left exactly as it is.
# ---------------------------------------------------------------------------

claimed() {
	[[ -f $MANIFEST ]] && grep --quiet --line-regexp --fixed-strings -- "$1 $2" "$MANIFEST"
}

# Is this a re-plant over a lab that has run before? Read now, because the
# manifest is rewritten below.
REPLANT=no
[[ -f $MANIFEST ]] && REPLANT=yes

# The export list is the only authentication NFS has here, so a machine that
# already serves exports is not one to add to. Two places hold them: any
# non-comment line in /etc/exports, and any drop-in in /etc/exports.d that this
# lab did not write. A running nfs-server with nothing exported is fine: the
# learner may have just installed it.
if [[ -e /etc/exports || -L /etc/exports ]]; then
	if [[ ! -r /etc/exports ]]; then
		die "/etc/exports exists but cannot be read (a dangling symlink?), so setup.sh cannot tell whether this machine is an NFS server. Fix or move it aside (sudo mv /etc/exports /etc/exports.orig) and run setup.sh again."
	fi
	if lines=$(grep --extended-regexp --invert-match -- '^[[:space:]]*(#|$)' /etc/exports); then
		die "/etc/exports already exports something, so this machine is an NFS server and this lab will not add to it. Lab 4 needs a machine that serves nothing yet. The lines are: $(tr '\n' ';' <<<"$lines")"
	fi
fi
if [[ -d $EXPORTS_DIR ]]; then
	# exportfs reads only *.exports; a README or a .dpkg-old here exports
	# nothing, so it is not evidence of an NFS server.
	for f in "$EXPORTS_DIR"/*.exports "$EXPORTS_DIR"/.[!.]*.exports; do
		[[ -e $f || -L $f ]] || continue
		claimed path "$f" || die "$f is an NFS export this lab did not create, so this machine is already an NFS server. Lab 4 will not add to it. If setup.sh was interrupted part-way, run sudo ./teardown.sh. Otherwise move it aside (sudo mv $f $f.orig) and run setup.sh again."
	done
elif [[ -e $EXPORTS_DIR || -L $EXPORTS_DIR ]]; then
	die "$EXPORTS_DIR exists and is not a directory. Move it aside and run setup.sh again."
fi

# Paths this script is about to write. Existing and claimed: ours, a re-plant
# may replace it. Existing and unclaimed: not ours, stop.
for p in "$SHARE" "$BUILD"; do
	if [[ -e $p || -L $p ]] && ! claimed path "$p"; then
		die "$p already exists and this lab did not create it. If setup.sh was interrupted part-way, run sudo ./teardown.sh. Otherwise move it aside (sudo mv $p $p.orig) and run setup.sh again."
	fi
done

# Containers and networks. The lab never makes these -- the learner does -- so
# the manifest has no line that could claim them. What says they are the
# learner's lab work is that an earlier plant happened: the README has them
# create exactly these names. Without an earlier plant, whatever carries the
# names is somebody else's, and teardown would remove it by name.
#
# On a re-plant nothing below is read, so docker is not even asked: a stopped
# daemon must not block putting the defects back.
if [[ $REPLANT == no ]] && command -v docker >/dev/null 2>&1; then
	if ! containers=$(docker ps --all --format '{{.Names}}' 2>/dev/null) || ! networks=$(docker network ls --format '{{.Name}}' 2>/dev/null); then
		die "docker is installed but will not answer, so setup.sh cannot tell whether llwl-node* containers or the $NET network already exist. Run: sudo systemctl start docker   and then run setup.sh again."
	fi
	if found=$(grep --extended-regexp -- '^llwl-node' <<<"$containers"); then
		die "a container this lab did not plant already has an llwl-node name: $(tr '\n' ' ' <<<"$found")- remove it (sudo docker rm --force <name>) or rename it (sudo docker rename <name> <newname>) and run setup.sh again."
	fi
	if grep --quiet --line-regexp --fixed-strings -- "$NET" <<<"$networks"; then
		die "a docker network named $NET already exists and this lab did not plant it. Remove it (sudo docker network rm $NET) and run setup.sh again."
	fi
fi

# Was /etc/exports.d here before the lab? A stock Ubuntu has none, so this
# script usually makes it, and then it is the lab's to remove. One that was
# already there is used but never claimed.
OWNS_EXPORTS_DIR=no
claimed path "$EXPORTS_DIR" && OWNS_EXPORTS_DIR=yes

# ---------------------------------------------------------------------------
# 1. The share. A directory owned by the learner with one file in it. On a
#    standard Ubuntu the learner is uid 1000, and so is a user in the ubuntu
#    container image, so from inside a container the file looks owned by
#    somebody else. Nothing here arranges that; it is what Part 5 is about.
#
#    Remove-before-write: a learner may have replaced a lab-owned name with a
#    symlink, and chmod or chown through one reaches whatever it points at. The
#    names are the lab's, so removing a link at one is correct, and what is
#    written afterwards is a regular file. Files the learner added inside the
#    share are theirs and are left.
# ---------------------------------------------------------------------------

mkdir -p "$LAB_STATE"
if [[ -L $SHARE ]]; then rm -f "$SHARE"; fi
mkdir -p "$SHARE"
chown --no-dereference "$OWNER:$OWNER_GROUP" "$SHARE"
chmod 0755 "$SHARE"

rm -f "$SEED"
cat >"$SEED" <<SEEDEOF
This file lives on the host, in the directory $SHARE.
If you can read it from inside a container over NFS, the export works.
Look at who owns it, then look at who owns it from inside the container.
SEEDEOF
chown --no-dereference "$OWNER:$OWNER_GROUP" "$SEED"
chmod 0644 "$SEED"

# ---------------------------------------------------------------------------
# 2. The export, wrong on purpose: it permits a network no container will ever
#    be on. Written to a drop-in, never to /etc/exports. Nothing activates it;
#    nfs-server reads it when the learner starts the service. The subnet is a
#    literal here and the export is never wider than one network: no * and no
#    0.0.0.0/0, ever.
# ---------------------------------------------------------------------------

if [[ ! -d $EXPORTS_DIR ]]; then
	mkdir "$EXPORTS_DIR"
	chown root:root "$EXPORTS_DIR"
	chmod 0755 "$EXPORTS_DIR"
	OWNS_EXPORTS_DIR=yes
fi
rm -f "$EXPORT_FILE"
cat >"$EXPORT_FILE" <<EXPORTEOF
# LLWL lab 4 -- planted by setup.sh. Which machines may mount the share.
$SHARE $WRONG_SUBNET(rw,sync,no_subtree_check)
EXPORTEOF
chown root:root "$EXPORT_FILE"
chmod 0644 "$EXPORT_FILE"

# On a re-plant over a running server, the file above is wrong again but the
# kernel's export table still holds whatever it held before -- the corrected
# export, on a solved lab -- so the mount would keep working and the lab would
# not actually be broken. `exportfs -r` makes the table match the file this lab
# just wrote. That is not activation: the no-activation rule is about a FIRST
# plant, on a machine where the package may not exist and nothing is being
# served. This is re-syncing a table to a file the lab owns. Note that
# `exportfs -r` resynchronises the kernel table from ALL export config, not
# only this lab's drop-in, so an ad-hoc export made between plants would be
# dropped. A first plant
# never gets here, and neither does a machine with no running server.
if [[ $REPLANT == yes ]] && command -v exportfs >/dev/null 2>&1 && systemctl is-active --quiet nfs-server 2>/dev/null; then
	exportfs -r || warn "exportfs -r failed; the kernel's export table may not match $EXPORT_FILE, and check.sh may not go red"
fi

# ---------------------------------------------------------------------------
# 3. The build directory. The tracked reference is copied here and the learner
#    edits the copy; the repository's file is only ever read. The copy is
#    removed first (see section 1), then written fresh, which is also what
#    restores the missing-package defect on a re-plant.
# ---------------------------------------------------------------------------

if [[ -L $BUILD ]]; then rm -f "$BUILD"; fi
mkdir -p "$BUILD"
chown --no-dereference "$OWNER:$OWNER_GROUP" "$BUILD"
chmod 0755 "$BUILD"
rm -f "$DOCKERFILE"
cat -- "$REFERENCE" >"$DOCKERFILE"
chown --no-dereference "$OWNER:$OWNER_GROUP" "$DOCKERFILE"
chmod 0644 "$DOCKERFILE"

# ---------------------------------------------------------------------------
# 4. Manifest. Only what setup.sh itself created: no account, no container, no
#    network, no image. Those are the learner's, and teardown finds them by
#    asking docker. /etc/exports.d is listed only if this lab made it.
# ---------------------------------------------------------------------------

exports_dir_line=""
[[ $OWNS_EXPORTS_DIR == yes ]] && exports_dir_line="path $EXPORTS_DIR"
rm -f "$MANIFEST"
cat >"$MANIFEST" <<MANIFESTEOF
# LLWL lab 4 manifest -- every object this lab owns, in creation order.
# teardown.sh removes these in reverse. Kinds: path, note.
note the share is owned by $OWNER, who is not an account this lab created
$exports_dir_line
path $EXPORT_FILE
path $SHARE
path $BUILD
MANIFESTEOF
chmod 0644 "$MANIFEST"

# ---------------------------------------------------------------------------
# 5. Briefing. Last, so it only prints after every step above has succeeded.
# ---------------------------------------------------------------------------

cat <<BRIEF

${C_BOLD}Lab 4 is planted.${C_OFF}

  Two containers are to share a directory over NFS. The directory is
  $SHARE, an export for it is already written, and
  the recipe for the image they run from is $DOCKERFILE.
  Neither is quite right yet.

  Start here:
      ./check.sh 1
      cat $DOCKERFILE

  Read ./README.md for the parts. Nothing here installs software for you:
  the README asks you to install docker.io and nfs-kernel-server yourself.

  Undo everything at any time with:  sudo ./teardown.sh

BRIEF
