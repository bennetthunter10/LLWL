#!/usr/bin/env bash
#
# Exam task con-t01 -- setup. Runs as root, through the exam runner.
#
# Plants a build context for a tiny image whose Dockerfile has one defect, so
# `docker build` stops with an error before it makes an image:
#
#   * hello.sh, the program, prints one line with a token made up for this plant;
#   * the Dockerfile copies it in under the wrong spelling of its name (Hello.sh,
#     capital H), which the build reports as a file that is not in the context.
#
# Docker itself is never changed: setup makes no container, no network and no
# image, and installs nothing. The build is the learner's to run. Setup needs the
# base image (alpine:3) on the machine already, because the runner makes no
# network calls; without it the task cannot be fairly set, and setup says so.
#
# The Dockerfile stamps a per-plant build id into the image as a label, and the
# record file keeps the token, that id and the hash of the program, so the
# checker can tell an image built from THIS Dockerfile from a lookalike or from
# one an earlier plant left behind (images are never removed, see teardown.sh).
#
# Idempotent: from a solved task it writes the context back as it was. It
# refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root
need_cmd docker
need_cmd sha256sum
need_cmd getent

# ---------------------------------------------------------------------------
# What here is already somebody else's, and what this task cannot do without.
# Decided before anything is created.
# ---------------------------------------------------------------------------

state=0
task_docker_state || state=$?
if ((state != 0)); then
	die "the docker daemon does not answer. Start it (sudo systemctl start docker), then start the task again."
fi
task_docker_need_image "$BASE_IMAGE"
task_refuse_unowned "$TASKDIR" "$BUILD"
task_refuse_nondir "$TASKDIR" "$BUILD"

# This plant's build id. The task owns the containers that carry it (the image
# the learner builds has it as a label, and a container inherits its image's
# labels), and teardown removes containers by it and by nothing else, only when
# the manifest says so. A re-plant first removes the containers of the plant
# before it, which an earlier build id still names.
uuid=$(</proc/sys/kernel/random/uuid)
token=${uuid//-/}
uuid=$(</proc/sys/kernel/random/uuid)
nonce=${uuid//-/}
if old=$(task_note_get "docker-nonce=") && [[ -n $old && $old != "$nonce" ]]; then
	task_docker_remove container "$NONCE_LABEL=$old" || die "containers of an earlier plant of this task could not be removed; see above."
fi
task_claim note "docker-nonce=$nonce"

# ---------------------------------------------------------------------------
# The build context. Parents before children, so teardown (which walks the
# manifest backwards) removes the context first and the state directory last.
# A re-plant removes the old context whole: it is this task's, and nothing in it
# is the learner's work product.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"
task_claim path "$BUILD"
if [[ -e $BUILD || -L $BUILD ]]; then
	mounted=0
	task_mounted_at_or_below "$BUILD" || mounted=$?
	((mounted == 1)) || die "cannot replace $BUILD: something is mounted at or below it, or findmnt cannot tell. Unmount it, then start the task again."
	rm -rf --one-file-system -- "$BUILD"
fi
mkdir -- "$BUILD"

plant_context "$token" "$nonce"

# What the checker compares against. Root-owned, readable, beside the context
# rather than in it: the context is the learner's to edit.
sha=$(sha256sum -- "$BUILD/hello.sh")
rm -f -- "$RECORD"
printf 'token=%s\nnonce=%s\napp_sha256=%s\n' "$token" "$nonce" "${sha%% *}" >"$RECORD"
chmod 0644 -- "$RECORD"
chown root:root -- "$RECORD"

# The context belongs to whoever ran sudo, so they can edit it without sudo; with
# nobody to give it to (or root), it stays root's and is edited with sudo.
owner=${SUDO_USER:-}
if [[ -n $owner && $owner != root ]] && getent passwd "$owner" >/dev/null 2>&1; then
	chown --recursive --no-dereference -- "$owner:$(id -gn -- "$owner")" "$BUILD"
fi
