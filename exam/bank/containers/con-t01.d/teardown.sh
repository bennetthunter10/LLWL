#!/usr/bin/env bash
#
# Exam task con-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the state directory, the build context in it, and a note that
# the task owns the label llwl.exam=con-t01. This removes:
#
#   * every container that carries that label (one started from the image the
#     learner built has it, because a container inherits its image's labels, and
#     so has one the checker started and could not stop), by label and never by
#     name or prefix;
#   * the context and the state directory, through the standard teardown.
#
# It never removes an image. Images are the learner's to remove (there is no
# image manifest kind, ever: a docker rmi on the wrong id is the most destructive
# line this repository could contain), so the ones carrying the label are named at
# the end, with the command. That is a report, not a failure.
#
# With docker stopped there is nothing to look at, so containers cannot be found:
# the files are still removed and the exit status says the containers were not.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

rc=0
owned=no
state=0
if task_manifest_trusted "$(task_manifest_file)" && task_manifest_has note "docker-label=$LABEL"; then
	owned=yes
fi

if [[ $owned == yes ]]; then
	task_docker_state || state=$?
	case $state in
	0) task_docker_remove container "$LABEL" || rc=1 ;;
	1) info "docker is not installed, so there are no containers to remove." ;;
	*)
		warn "the docker daemon does not answer, so containers carrying $LABEL could not be looked for. Start docker, then: sudo docker ps --all --filter label=$LABEL"
		rc=1
		;;
	esac
fi

task_teardown_standard || rc=$?

if [[ $owned == yes && $state == 0 ]]; then
	task_docker_report_images "$LABEL" || true
fi

exit "$rc"
