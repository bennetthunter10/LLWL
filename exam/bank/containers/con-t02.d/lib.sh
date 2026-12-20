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

# image_present -- is the image both containers run from on this machine?
image_present() {
	task_docker image inspect "$IMAGE" >/dev/null 2>&1
}

# responder_script -- the shell program the web container runs: it writes a one-shot
# HTTP/1.0 responder (which reads the request up to the blank line, then answers
# with the page in $PAGE) and serves it with busybox nc -lk, alpine having no httpd
# applet.
responder_script() {
	cat <<'RESPONDER'
cat >/respond.sh <<"R"
#!/bin/sh
while read -r line; do
	case $line in "" | "$(printf "\r")") break ;; esac
done
printf "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %s\r\nConnection: close\r\n\r\n%s\n" "$((${#PAGE} + 1))" "$PAGE"
R
chmod 0755 /respond.sh
exec nc -lk -p 80 -e /respond.sh
RESPONDER
}

# The page the web container serves, for a token.
page_for() {
	printf 'llwl-exam-web: the page is up. token=%s\n' "$1"
}

# record_get KEY -- print the value of KEY from the record file, or fail. Parsed
# line by line as text, never sourced: the file is a file on disk.
record_get() {
	local line
	[[ -r $RECORD ]] || return 1
	while IFS= read -r line || [[ -n $line ]]; do
		if [[ $line == "$1="* ]]; then
			printf '%s\n' "${line#*=}"
			return 0
		fi
	done <"$RECORD"
	return 1
}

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
