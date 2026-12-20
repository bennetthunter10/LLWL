#!/usr/bin/env bash
#
# Exam task con-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it finds the image you built and runs it. An image counts only if
# it is what building THIS task's Dockerfile makes, and the rule is the same for
# every way of getting there (fix the COPY line, rename the file in the context,
# build with any tag or none):
#
#   * it carries both labels the Dockerfile declares: llwl.exam=con-t01 and the
#     build id setup stamped into the Dockerfile for this plant. An image left by
#     an earlier plant, or tagged from some other image, has the wrong id or none;
#   * its history holds a COPY (or ADD) step: the program arrived through a
#     build, not through docker commit or docker import;
#   * it still runs /app/hello.sh by default (a different default command, such as
#     one that just echoes the answer, is a different image);
#   * /app/hello.sh in the image has the hash of the program setup wrote, so the
#     program has not been replaced or edited;
#   * and `docker run` of it prints the program's line, token and all.
#
# The container that does the running is named, labelled and removed here on every
# path, so a program that never exits cannot leave one behind. Docker is reached
# through sudo -n, as in the labs: the learner is never put in the docker group.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_cmd docker
need_cmd timeout
refuse_root

if ! sudo -n true 2>/dev/null; then
	info "This checker talks to docker, which needs sudo once."
	sudo -v || die "no sudo available"
fi
TASK_DOCKER=(sudo -n docker)

state=0
task_docker_state || state=$?
((state == 0)) || die "the docker daemon does not answer; start it before checking."

token=$(record_get token) || die "this task's record is missing ($RECORD); start the task again."
nonce=$(record_get nonce) || die "this task's record is incomplete; start the task again."
app_sha=$(record_get app_sha256) || die "this task's record is incomplete; start the task again."
expected="llwl-exam-ok:$token"

RUN_NAME=llwl-exam-con-t01-check-$$
RUN_OUT=""
cleanup() { task_docker rm --force -- "$RUN_NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# run_image OPTIONS... IMAGE [COMMAND...] -- docker run it with no network and no
# pull, under a time limit, into RUN_OUT (stdout only), then remove the container
# whatever happened: a timeout stops the docker client, not the program in it.
run_image() {
	local rc=0
	RUN_OUT=$(task_docker_timeout 30 run --rm --pull never --network none \
		--name "$RUN_NAME" --label "$LABEL" --label "$NONCE_LABEL=$nonce" "$@" 2>/dev/null) || rc=$?
	cleanup
	return "$rc"
}

# image_problems ID -- one line for each way the image is not the one this task
# wants; nothing printed means it is.
image_problems() {
	local id=$1 cmd hist sum
	cmd=$(task_docker image inspect --format '{{json .Config.Cmd}} {{json .Config.Entrypoint}}' -- "$id" 2>/dev/null) || {
		echo "it cannot be inspected"
		return 0
	}
	case $cmd in
	"[\"$APP\"] null" | "[\"$APP\"] []" | "[\"/bin/sh\",\"-c\",\"$APP\"] null" | "[\"/bin/sh\",\"-c\",\"$APP\"] []") ;;
	*) echo "its default command is not $APP" ;;
	esac
	# A COPY or ADD that puts something under /app: the legacy builder writes
	# "COPY file:<sha> in /app/hello.sh", BuildKit "COPY hello.sh /app/hello.sh #
	# buildkit". The base image's own ADD of its root filesystem puts nothing
	# there, so it does not count.
	hist=$(task_docker history --no-trunc --format '{{.CreatedBy}}' -- "$id" 2>/dev/null | grep -E '(COPY|ADD) .*/app' || true)
	if [[ -z $hist ]]; then
		echo "no COPY step is in its history: it was not built from a Dockerfile that copies a program in"
	fi
	if run_image --entrypoint sha256sum "$id" "$APP"; then
		sum=${RUN_OUT%% *}
		[[ $sum == "$app_sha" ]] || echo "$APP in the image is not the program this task shipped"
	else
		echo "$APP cannot be read in the image"
	fi
	if run_image "$id"; then
		[[ $RUN_OUT == "$expected" ]] || echo "running it prints '${RUN_OUT:0:60}', not the program's line"
	else
		echo "running it fails (or does not finish in 30 seconds)"
	fi
}

section "an image built from this task's Dockerfile"

# Tagged images, then untagged ones (a build with no -t): the default listing
# leaves the second kind out. Both carry this plant's labels.
candidates=$({
	task_docker images --quiet --filter "label=$LABEL" --filter "label=$NONCE_LABEL=$nonce" 2>/dev/null || true
	task_docker images --quiet --filter dangling=true --filter "label=$LABEL" --filter "label=$NONCE_LABEL=$nonce" 2>/dev/null || true
} | sort -u)

if [[ -z $candidates ]]; then
	fail "no image carries the labels $LABEL and $NONCE_LABEL=<this task's build id>"
else
	good=""
	failing=""
	for id in $candidates; do
		problems=$(image_problems "$id")
		if [[ -z $problems ]]; then
			good=$id
			break
		fi
		failing+="$id"$'\n'"$problems"$'\n'
	done
	if [[ -n $good ]]; then
		pass "image $good carries the task's labels, was built with a COPY step, runs $APP by default and prints the program's line"
	else
		while IFS= read -r line; do
			[[ -n $line ]] || continue
			if [[ $line =~ ^[0-9a-f]+$ ]]; then
				fail "image $line:"
			else
				note "$line"
			fi
		done <<<"$failing"
	fi
fi

finish
