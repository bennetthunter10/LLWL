#!/usr/bin/env bash
#
# Exam task con-t02 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the state directory and notes naming the two containers and
# the network the task made. This removes, through remove_ours:
#
#   * every container that carries the label llwl.exam=con-t02, and the containers
#     named exactly llwl-exam-web or llwl-exam-client when the manifest says the
#     task made that name (a learner who recreated the client without the label
#     still gets it taken down; a container that merely has the name, with no note,
#     is left alone);
#   * then the network, by label or by its exact name with its note. A network
#     something else is attached to is not forced: docker's refusal, which names
#     what is attached, is reported and the exit status says so.
#
# Never a prefix, never docker's name filter, no prune, and no image or volume
# removal. Containers and networks the learner added under other names, without our
# label, are not this task's and are not touched.
#
# With docker stopped, nothing can be looked for: the files are still removed and
# the exit status says the containers were not.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

rc=0
state=0
docker_rc=0
claims=()
# Said before the standard teardown drops the notes. The task has run here if the
# manifest holds its state directory, or notes a failed earlier teardown put back.
if task_manifest_trusted "$(task_manifest_file)"; then
	for n in "container=$WEB" "container=$CLIENT" "network=$NET"; do
		if task_manifest_has note "$n"; then claims[${#claims[@]}]=$n; fi
	done
fi
if ((${#claims[@]} > 0)) || { task_manifest_trusted "$(task_manifest_file)" && task_manifest_has path "$TASKDIR"; }; then
	task_docker_state || state=$?
	case $state in
	0) remove_ours || docker_rc=1 ;;
	1) info "docker is not installed, so there are no containers or networks to remove." ;;
	*)
		warn "the docker daemon does not answer, so this task's containers and network could not be looked for. Start docker, then remove them: sudo docker rm --force $WEB $CLIENT; sudo docker network rm $NET   (sudo docker ps --all --filter label=$LABEL lists anything else it labelled)"
		docker_rc=1
		;;
	esac
fi
rc=$docker_rc

task_teardown_standard || rc=$?
# The docker step failed: put the notes back, so that the next teardown or setup
# still knows the containers and the network are this task's.
if ((docker_rc)); then
	keep_claims ${claims[@]+"${claims[@]}"} || rc=1
fi
exit "$rc"
