# shellcheck shell=bash
#
# Names and probes for exam task con-t02. Source this file, don't execute it.
# Setup, teardown and the checker agree on the names here.
#
# The record file holds what setup learned about the web container, written as
# root and read by the checker as the learner (the directory and the file are
# world-readable; the checker is proving what answers, not hiding the answer):
#
#   web_id   the full id of the web container, the one thing a replacement cannot
#            copy: a new container, with the same name, labels and page, has
#            another id
#   token    the token in the page the web container serves

# shellcheck source=../../../lib/task-docker.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../../../lib/task-docker.sh"

STATE=${EXAM_STATE_DIR:-/var/lib/llwl-exam}
TASKDIR=$STATE/con-t02
RECORD=$TASKDIR/record

LABEL=llwl.exam=con-t02
NET=llwl-exam-net
WEB=llwl-exam-web
CLIENT=llwl-exam-client
IMAGE=alpine:3

# responder_script -- the shell program the web container runs: it writes a one-shot
# HTTP/1.0 responder and serves it with busybox nc -lk, alpine having no httpd
# applet. The responder appends the request line ("GET /path HTTP/1.1") to
# /tmp/requests BEFORE it answers, in one printf, which is one write() to a file
# opened for appending: lines from requests that arrive at the same moment do not
# mix. Then it reads the headers up to the blank line and answers with the page in
# $PAGE. The log is how the checker knows a request really reached this container.
responder_script() {
	cat <<'RESPONDER'
cat >/respond.sh <<"R"
#!/bin/sh
read -r request
request=${request%"$(printf "\r")"}
printf "%s\n" "$request" >>/tmp/requests
while read -r line; do
	case $line in "" | "$(printf "\r")") break ;; esac
done
printf "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %s\r\nConnection: close\r\n\r\n%s\n" "$((${#PAGE} + 1))" "$PAGE"
R
chmod 0755 /respond.sh
exec nc -lk -p 80 -e /respond.sh
RESPONDER
}

# start_web PAGE -- run the web container on the task's network, serving PAGE (see
# responder_script). --init, so that docker stop does not wait ten seconds for a
# PID 1 that ignores SIGTERM; --pull never, because the runner makes no network calls.
start_web() {
	task_docker run --detach --init --pull never --name "$WEB" --network "$NET" --label "$LABEL" \
		--env "PAGE=$1" --entrypoint sh "$IMAGE" -c "$(responder_script)" >/dev/null
}

# start_client -- run the client container on docker's default bridge.
start_client() {
	task_docker run --detach --init --pull never --name "$CLIENT" --label "$LABEL" "$IMAGE" sleep infinity >/dev/null
}

# The page the web container serves, for a token.
page_for() {
	printf 'llwl-exam-web: the page is up. token=%s\n' "$1"
}

# record_get KEY -- print the value of KEY from the record file, or fail.
record_get() { task_record_get "$RECORD" "$1"; }

# claimed_containers -- the container names the manifest says this task made, one per
# line. A name is on the task's list only if its note is there: a container that
# merely has the name is somebody's, and is left alone.
claimed_containers() {
	local n
	task_manifest_trusted "$(task_manifest_file)" || return 0
	for n in "$WEB" "$CLIENT"; do
		if task_manifest_has note "container=$n"; then printf '%s\n' "$n"; fi
	done
}

# remove_ours -- take this task's containers, then its network, out of docker:
# anything carrying the label, plus the exact names the manifest claims. Containers
# first, because a network that has an endpoint cannot be removed. Returns 1 if
# docker would not answer or something could not be removed.
remove_ours() {
	local rc=0 names=() n nets=()
	while IFS= read -r n; do
		[[ -z $n ]] || names[${#names[@]}]=$n
	done < <(claimed_containers)
	task_docker_remove container "$LABEL" ${names[@]+"${names[@]}"} || rc=1
	if task_manifest_trusted "$(task_manifest_file)" && task_manifest_has note "network=$NET"; then
		nets[0]=$NET
	fi
	task_docker_remove network "$LABEL" ${nets[@]+"${nets[@]}"} || rc=1
	return "$rc"
}

# keep_claims -- put this task's notes back into the manifest after the standard
# teardown has dropped them, for a teardown whose docker step failed: the
# containers or the network may still be there, and the notes are what lets the
# next teardown (or setup, which refuses a leftover it has no note for) know they
# are this task's.
keep_claims() {
	local n rc=0
	for n in "$@"; do
		task_manifest_add note "$n" || rc=1
	done
	return "$rc"
}
