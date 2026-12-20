# shellcheck shell=bash
#
# Docker helpers for hands-on exam tasks. Source this file, don't execute it.
# A task's lib.sh sources it, and so do the task's setup.sh, check.sh and
# teardown.sh through that lib.sh:
#
#     source "$HERE/../../../lib/task-docker.sh"
#
# The rules are the ones in exercises/README.md, "Labs that use Docker":
#
#   * A container or a network is picked by the label the task put on it
#     (llwl.exam=<task id>), or by an EXACT name the caller lists, which the
#     caller lists only if the task's manifest says the task made that name. Never
#     by prefix, never by docker's own name= filter (a substring match).
#   * Nothing here prunes, and nothing here removes an image or a volume. Images
#     a learner built are REPORTED, with the command to remove them, and left.
#   * Docker's own networks (bridge, host, none) are never picked.
#
# The manifest has no container, network or image kind, so a task that creates
# containers or a network records them as notes ("container=llwl-exam-web"),
# before it creates them, and its teardown reads the notes back with
# task_manifest_has before the standard teardown drops them.
#
# TASK_DOCKER_BIN is the name task_docker_state looks for on the PATH (default
# docker; the tests point it at a name that does not exist).
#
# TASK_DOCKER is the command that reaches docker, default "docker". A setup or a
# teardown runs as root and uses that. A checker is not root and sets it to
# (sudo -n docker): the learner is never put in the docker group, because
# membership is passwordless root.
#
# Like the rest of exam/lib this runs on bash 3.2.

# shellcheck source=task-common.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/task-common.sh"

if [[ -z ${TASK_DOCKER[0]:-} ]]; then TASK_DOCKER=(docker); fi

# task_docker ARGS... -- run docker with ARGS, the way this script reaches it.
task_docker() {
	"${TASK_DOCKER[@]}" "$@"
}

# task_docker_timeout SECONDS ARGS... -- task_docker, under timeout, with the timeout
# running where docker does: after the sudo in (sudo -n docker), not before it. An
# unprivileged timeout cannot signal the root-owned sudo it was started on, so
# "timeout 30 sudo -n docker run ..." never ends a run that hangs. After the
# limit docker is sent TERM, and KILL five seconds later. Stopping the docker
# client does not stop the program in a container: whoever starts a container here
# names it, and removes it afterwards.
task_docker_timeout() {
	local secs=${1-} n=${#TASK_DOCKER[@]} i
	local -a pre=()
	shift
	for ((i = 0; i < n - 1; i++)); do pre[i]=${TASK_DOCKER[i]}; done
	${pre[@]+"${pre[@]}"} timeout --kill-after=5 "$secs" "${TASK_DOCKER[n - 1]}" "$@"
}

# task_docker_state -- 0 if docker is installed and its daemon answers, 1 if the
# docker command is not installed, 2 if it is but the daemon does not answer.
# "Not installed" and "would not answer" are different: the first means there is
# nothing of ours to find, the second means nobody could look.
task_docker_state() {
	command -v "${TASK_DOCKER_BIN:-docker}" >/dev/null 2>&1 || return 1
	task_docker info >/dev/null 2>&1 || return 2
}

# task_docker_need_image IMAGE -- die unless IMAGE is already on this machine. A
# task's setup calls it: the runner pulls nothing, so a task that needs a base
# image cannot be set fairly without it, and the message says how to get it.
task_docker_need_image() {
	if ! task_docker image inspect "$1" >/dev/null 2>&1; then
		die "this task needs the image $1 on this machine, and the runner pulls nothing. Pull it once (sudo docker pull $1), then start the task again."
	fi
}

# task_docker_pick KIND LABEL [NAME...] -- print the full id of every KIND
# (container or network) that carries the label LABEL (key=value, matched whole)
# or whose name is exactly one of the NAMEs, one per line, each once. Returns 1,
# printing nothing, if docker will not answer or KIND is not one of those two.
# Names are compared here, in the shell, never by docker's substring filter, and
# docker's own bridge, host and none are never picked by name.
task_docker_pick() {
	local kind=${1-} label=${2-} labelled all id name n out
	shift 2 || return 1
	case $kind in
	container)
		labelled=$(task_docker ps --all --no-trunc --quiet --filter "label=$label" 2>/dev/null) || return 1
		all=$(task_docker ps --all --no-trunc --format '{{.ID}} {{.Names}}' 2>/dev/null) || return 1
		;;
	network)
		labelled=$(task_docker network ls --no-trunc --quiet --filter "label=$label" 2>/dev/null) || return 1
		all=$(task_docker network ls --no-trunc --format '{{.ID}} {{.Name}}' 2>/dev/null) || return 1
		;;
	*) return 1 ;;
	esac
	out=$labelled
	while read -r id name; do
		[[ -n ${id:-} ]] || continue
		for n in "$@"; do
			case $n in bridge | host | none) continue ;; esac
			if [[ ${name:-} == "$n" ]]; then out="$out"$'\n'"$id"; fi
		done
	done <<<"$all"
	printf '%s\n' "$out" | sed '/^$/d' | sort -u
}

# task_docker_remove KIND LABEL [NAME...] -- remove what task_docker_pick finds,
# one by one, saying what it removes and why a removal failed. A container goes
# with --force (it may be running) and --volumes (its own anonymous volumes
# only). A network that something is still attached to is NOT forced: docker's
# refusal, which names what is attached, is passed on. Returns 0 if everything
# picked is gone (or nothing was picked), 1 if docker would not answer or one
# removal failed.
task_docker_remove() {
	local kind=${1-} label=${2-} ids id name err rc=0
	shift 2 || return 1
	if ! ids=$(task_docker_pick "$kind" "$label" "$@"); then
		warn "docker would not list ${kind}s, so this task's could not be found."
		return 1
	fi
	while IFS= read -r id; do
		[[ -n $id ]] || continue
		name=$(task_docker "$kind" inspect --format '{{.Name}}' -- "$id" 2>/dev/null || true)
		info "removing $kind ${name#/} (${id:0:12})"
		case $kind in
		container) err=$(task_docker rm --force --volumes -- "$id" 2>&1 >/dev/null) || err=${err:-failed} ;;
		*) err=$(task_docker network rm -- "$id" 2>&1 >/dev/null) || err=${err:-failed} ;;
		esac
		if [[ -n $err ]] && task_docker "$kind" inspect -- "$id" >/dev/null 2>&1; then
			warn "could not remove $kind ${name#/} (${id:0:12}): ${err//$'\n'/ }"
			rc=1
		fi
	done <<<"$ids"
	return "$rc"
}

# task_docker_report_images LABEL -- say which images carry the label LABEL, tagged
# or not, and how a person removes them. Never removes one: the label says a
# learner built it, not that nothing else uses it. Returns 1 only if docker would
# not list images. The default listing leaves out untagged (dangling) images, so
# they are asked for separately and merged by id.
task_docker_report_images() {
	local label=${1-} tagged untagged images img_id img_name
	if ! tagged=$(task_docker images --filter "label=$label" --format '{{.ID}} {{.Repository}}:{{.Tag}}' 2>/dev/null) ||
		! untagged=$(task_docker images --filter dangling=true --filter "label=$label" --format '{{.ID}} {{.Repository}}:{{.Tag}}' 2>/dev/null); then
		warn "could not list images, so any carrying $label were not reported."
		return 1
	fi
	images=$(printf '%s\n%s\n' "$tagged" "$untagged" | sed '/^$/d' | sort -u)
	[[ -n $images ]] || return 0
	warn "Left in place (this task never removes images). Images carrying $label:"
	while read -r img_id img_name; do
		warn "  - $img_name    remove it yourself with: sudo docker rmi $img_id"
	done <<<"$images"
}
