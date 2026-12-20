#!/usr/bin/env bash
#
# Exam task con-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the state directory, the build context in it, and a note with
# this plant's build id. This removes:
#
#   * every container that carries that build id as the label llwl.exam.nonce (one
#     started from the image the learner built has it, because a container
#     inherits its image's labels, and so has one the checker started and could
#     not stop), by label and never by name or prefix;
#   * the context and the state directory, through the standard teardown.
#
# It never removes an image. Images are the learner's to remove (there is no
# image manifest kind, ever: a docker rmi on the wrong id is the most destructive
# line this repository could contain), so the ones carrying the label are named at
# the end, with the command. That is a report, not a failure.
#
# With docker stopped there is nothing to look at, so containers cannot be found:
# the files are still removed, the exit status says the containers were not, and
# the note with the build id is put back so the next teardown can find them.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

state=0
docker_rc=0
# Read before the standard teardown drops the notes.
nonce=$(task_note_get "docker-nonce=" || true)

if [[ -n $nonce ]]; then
	task_docker_state || state=$?
	case $state in
	0) task_docker_remove container "$NONCE_LABEL=$nonce" || docker_rc=1 ;;
	1) info "docker is not installed, so there are no containers to remove." ;;
	*)
		warn "the docker daemon does not answer, so this task's containers could not be looked for. Start docker, then: sudo docker ps --all --filter label=$NONCE_LABEL=$nonce   and remove what it lists with: sudo docker rm --force <name>"
		docker_rc=1
		;;
	esac
fi
rc=$docker_rc

task_teardown_standard || rc=$?

# The containers could not be dealt with: keep the claim, so that the next
# teardown (or a re-plant, which removes the containers of the plant before it)
# still knows which build id to look for.
if ((docker_rc)); then
	task_manifest_add note "docker-nonce=$nonce" || rc=1
fi

if [[ -n $nonce && $state == 0 ]]; then
	task_docker_report_images "$LABEL" || true
fi

exit "$rc"
