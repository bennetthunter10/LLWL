#!/usr/bin/env bash
#
# Exam task con-t02 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it asks the client to fetch the web container's page, from inside
# the client, and then asks whether what answered is the real web container.
#
#   * the web container is the one setup made: the same container id (recorded at
#     setup; a new container with the same name, labels and page has another),
#     running, still labelled llwl.exam=con-t02;
#   * the client is running, labelled, and keeps its own network namespace. The
#     rule on host networking: a client on the host's network (--network host), or
#     one sharing another container's (--network container:...), reaches the web
#     container because it is not isolated at all, which hides the symptom instead
#     of fixing it, so it fails. A client may be on the default bridge, on
#     llwl-exam-net, or on both, and on no other network;
#   * `docker exec llwl-exam-client wget` of http://<an address of the web
#     container>/ returns the page with this plant's token. The fetch is made from
#     inside the client, to the web container's own address on whichever network
#     it is on, so a port published on the host, or a fetch from the host or from
#     somewhere else, does not count.
#
# Docker is reached through sudo -n, as in the labs: the learner is never put in
# the docker group. The only thing this runs inside a container is that wget.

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
client_fmt="{{.State.Running}}|{{index .Config.Labels \"llwl.exam\"}}|{{.HostConfig.NetworkMode}}|{{range \$k, \$v := .NetworkSettings.Networks}}{{\$k}} {{end}}"
if cl=$(task_docker container inspect --format "$client_fmt" -- "$CLIENT" 2>/dev/null); then
	IFS='|' read -r running lbl mode nets <<<"$cl"
	bad_net=""
	for n in $nets; do
		case $n in bridge | "$NET") ;; *) bad_net+="$n " ;; esac
	done
	case $mode in default | bridge | "$NET") mode_ok=yes ;; *) mode_ok=no ;; esac
	if [[ $running != true ]]; then
		fail "$CLIENT is not running"
	elif [[ $lbl != con-t02 ]]; then
		fail "$CLIENT does not carry the label $LABEL"
	elif [[ $mode_ok != yes || -n $bad_net ]]; then
		fail "$CLIENT is not in a network namespace of its own on the default bridge or $NET (network mode '$mode', networks: ${nets:-none})"
	else
		pass "$CLIENT is running, labelled, and not on the host's network"
		client_ok=yes
	fi
else
	fail "there is no container called $CLIENT"
fi

# --- the fetch ------------------------------------------------------------------

if [[ $web_ok == yes && $client_ok == yes ]]; then
	ips=$(task_docker container inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' -- "$WEB" 2>/dev/null || true)
	reached=""
	tried=""
	for ip in $ips; do
		# A stopped container prints "invalid IP", and an empty one nothing: only a
		# dotted address is asked for.
		[[ $ip =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
		tried+="$ip "
		got=$(task_docker_timeout 15 exec "$CLIENT" wget -q -O- -T 3 "http://$ip/" 2>/dev/null || true)
		if [[ $got == "$page" ]]; then
			reached=$ip
			break
		fi
	done
	if [[ -n $reached ]]; then
		pass "from inside $CLIENT, http://$reached/ returns $WEB's page"
	elif [[ -n $tried ]]; then
		fail "from inside $CLIENT, fetching the page at ${tried% } fails or times out"
	else
		fail "$WEB has no address to fetch from"
	fi
else
	fail "the page was not fetched: it needs the original $WEB and a valid $CLIENT"
fi

finish
