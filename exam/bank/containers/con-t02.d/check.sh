#!/usr/bin/env bash
#
# Exam task con-t02 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it asks the client to fetch a page from the web container, from
# inside the client, and then asks the web container whether it was really asked.
#
#   * the web container is the one setup made: the same container id (recorded at
#     setup; a new container with the same name, labels and page has another),
#     running, still labelled llwl.exam=con-t02;
#   * the client is running, labelled, and has a network namespace of its own. The
#     rule on host networking: a client on the host's network (--network host),
#     with no network (none), or sharing another container's namespace
#     (container:...) reaches the web container because it is not isolated at all,
#     or says nothing about isolation, so each of those fails. Any other network
#     setup is the learner's to choose: the default bridge, llwl-exam-net, a new
#     network, by name or by id;
#   * `docker exec llwl-exam-client /bin/busybox wget` of http://<an address of the
#     web container>/<a path invented for this check> returns the page with this
#     plant's token, AND the web container's own request log, read with docker exec
#     in the web container, holds that exact path. Printing the right words is not
#     enough: a stand-in for wget in the client (a script in /usr/local/bin, a
#     replaced busybox) can print the page but cannot make the request appear in
#     the log of a container it never reached. The path is new every time, so it
#     cannot be prepared;
#   * and the two containers share a network: the client reached the web container
#     over one they are both on, not by a route made outside docker's networks.
#
# The fetch is made from inside the client, to the web container's own address on
# whichever network it is on, so a port published on the host, or a fetch from the
# host or from somewhere else, does not count.
#
# Docker is reached through sudo -n, as in the labs: the learner is never put in
# the docker group. The only things this runs inside a container are that wget, in
# the client, and a grep of the request log, in the web container.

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

web_id=$(record_get web_id) || die "this task's record is missing ($RECORD); start the task again."
token=$(record_get token) || die "this task's record is incomplete; start the task again."
page=$(page_for "$token")
page=${page%$'\n'}

section "$WEB and $CLIENT"

# --- the web container is the original ----------------------------------------

web_ok=no
if web=$(task_docker container inspect --format '{{.Id}}|{{.State.Running}}|{{index .Config.Labels "llwl.exam"}}' -- "$WEB" 2>/dev/null); then
	IFS='|' read -r id running lbl <<<"$web"
	if [[ $id != "$web_id" ]]; then
		fail "$WEB is not the container this task started (it has been replaced)"
	elif [[ $running != true ]]; then
		fail "$WEB is not running"
	elif [[ $lbl != con-t02 ]]; then
		fail "$WEB no longer carries the label $LABEL"
	else
		pass "$WEB is the original container, running, with its label"
		web_ok=yes
	fi
else
	fail "there is no container called $WEB"
fi

# --- the client keeps its isolation -------------------------------------------

client_ok=no
client_fmt="{{.State.Running}}|{{index .Config.Labels \"llwl.exam\"}}|{{.HostConfig.NetworkMode}}"
if cl=$(task_docker container inspect --format "$client_fmt" -- "$CLIENT" 2>/dev/null); then
	IFS='|' read -r running lbl mode <<<"$cl"
	if [[ $running != true ]]; then
		fail "$CLIENT is not running"
	elif [[ $lbl != con-t02 ]]; then
		fail "$CLIENT does not carry the label $LABEL"
	else
		case $mode in
		host | none | container:*)
			fail "$CLIENT does not have a network namespace of its own (network mode '${mode:0:20}')"
			;;
		*)
			pass "$CLIENT is running, labelled, and has a network namespace of its own"
			client_ok=yes
			;;
		esac
	fi
else
	fail "there is no container called $CLIENT"
fi

# --- the fetch ------------------------------------------------------------------

# net_ids CONTAINER -- the ids of the networks CONTAINER is attached to.
net_ids() {
	task_docker container inspect --format '{{range .NetworkSettings.Networks}}{{.NetworkID}} {{end}}' -- "$1" 2>/dev/null || true
}

if [[ $web_ok == yes && $client_ok == yes ]]; then
	ips=$(task_docker container inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' -- "$WEB" 2>/dev/null || true)
	reached=""
	tried=""
	unlogged=""
	for ip in $ips; do
		# A stopped container prints "invalid IP", and an empty one nothing: only a
		# dotted address is asked for.
		[[ $ip =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
		tried+="$ip "
		path="llwl-$RANDOM-$$-$SECONDS"
		got=$(task_docker_timeout 15 exec "$CLIENT" /bin/busybox wget -q -O- -T 3 "http://$ip/$path" 2>/dev/null || true)
		[[ $got == "$page" ]] || continue
		# The web container's own log: was this request really made to it?
		if task_docker_timeout 15 exec "$WEB" grep -Fq -- "GET /$path " /tmp/requests 2>/dev/null; then
			reached=$ip
			break
		fi
		unlogged+="$ip "
	done
	if [[ -n $reached ]]; then
		pass "from inside $CLIENT, http://$reached/ returns $WEB's page, and $WEB logged the request"
		shared=no
		cn=" $(net_ids "$CLIENT")"
		for id in $(net_ids "$WEB"); do
			case $cn in *" $id "*) shared=yes ;; esac
		done
		if [[ $shared == yes ]]; then
			pass "$CLIENT and $WEB are on a network in common"
		else
			fail "$CLIENT reached $WEB, but not over a docker network the two containers share"
		fi
	elif [[ -n $unlogged ]]; then
		fail "from inside $CLIENT the page at ${unlogged% } came back, but $WEB has no record of the request: something other than $WEB answered"
	elif [[ -n $tried ]]; then
		fail "from inside $CLIENT, fetching the page at ${tried% } fails or times out"
	else
		fail "$WEB has no address to fetch from"
	fi
else
	fail "the page was not fetched: it needs the original $WEB and a valid $CLIENT"
fi

finish
