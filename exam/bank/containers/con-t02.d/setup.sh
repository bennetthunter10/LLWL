#!/usr/bin/env bash
#
# Exam task con-t02 -- setup. Runs as root, through the exam runner.
#
# Plants two containers that cannot reach each other:
#
#   * llwl-exam-web, on a user-defined bridge network, llwl-exam-net, serves one
#     page on port 80 with a token made up for this plant (busybox nc as a one-shot
#     HTTP responder; alpine has no httpd applet);
#   * llwl-exam-client, on docker's default bridge, sleeps and is there to run
#     commands in.
#
# Two bridge networks are isolated from each other, so the client's wget of the
# web container's address times out, and the web container's name does not resolve
# on the default bridge at all. Setup checks that is so before it hands the
# machine over, and gives up if docker does not isolate (a docker with iptables
# turned off, say), because then there is nothing for the learner to fix.
#
# Everything carries the label llwl.exam=con-t02. The manifest has no container or
# network kind, so each is a note ("container=llwl-exam-web", "network=llwl-exam-net")
# written BEFORE it is created, and teardown acts on a name only when its note is
# there. Setup needs the image alpine:3 on the machine already, because the runner
# makes no network calls, and installs nothing. It refuses to take over a container
# or network that merely has one of these names: it was not made by this task.
#
# Idempotent: from a solved task it removes this task's containers and network and
# plants them again. Nothing else is touched.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root
need_cmd docker

# ---------------------------------------------------------------------------
# What here is already somebody else's, and what this task cannot do without.
# Decided before anything is created.
# ---------------------------------------------------------------------------

state=0
task_docker_state || state=$?
if ((state != 0)); then
	die "the docker daemon does not answer. Start it (sudo systemctl start docker), then start the task again."
fi
if ! image_present; then
	die "this task needs the image $IMAGE on this machine, and the runner pulls nothing. Pull it once (sudo docker pull $IMAGE), then start the task again."
fi
task_refuse_unowned "$TASKDIR"
task_refuse_nondir "$TASKDIR"

# A name is ours only if an earlier plant of this task recorded it. Anything that
# has the name, or carries our label, and is not on that list, stops the task.
all_containers=$(task_docker ps --all --format '{{.Names}}') || die "docker would not list containers."
all_networks=$(task_docker network ls --format '{{.Name}}') || die "docker would not list networks."
for n in "$WEB" "$CLIENT"; do
	if grep -Fxq -- "$n" <<<"$all_containers" && ! task_manifest_has note "container=$n"; then
		die "a container called $n already exists and this task did not create it. Rename or remove it, then start the task again."
	fi
done
if grep -Fxq -- "$NET" <<<"$all_networks" && ! task_manifest_has note "network=$NET"; then
	die "a docker network called $NET already exists and this task did not create it. Remove it, then start the task again."
fi
if [[ -z $(claimed_containers) ]] && ! task_manifest_has note "network=$NET"; then
	stray=$(task_docker_pick container "$LABEL") || die "docker would not list containers."
	[[ -z $stray ]] || die "a container labelled $LABEL exists and this task did not create it. Remove it, then start the task again."
	stray=$(task_docker_pick network "$LABEL") || die "docker would not list networks."
	[[ -z $stray ]] || die "a network labelled $LABEL exists and this task did not create it. Remove it, then start the task again."
fi

# ---------------------------------------------------------------------------
# A re-plant: this task's own containers and network go first.
# ---------------------------------------------------------------------------

remove_ours || die "an earlier plant of this task could not be taken down; see above."

# ---------------------------------------------------------------------------
# Record, then create. Parents before children, so teardown (which walks the
# manifest backwards) removes the state directory last.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"
rm -f -- "$RECORD"
task_claim note "network=$NET"
task_claim note "container=$WEB"
task_claim note "container=$CLIENT"

uuid=$(</proc/sys/kernel/random/uuid)
token=${uuid//-/}
page=$(page_for "$token")
page=${page%$'\n'}

# The web container serves its page from the environment (see responder_script).
# --init, so that docker stop does not wait ten seconds for a PID 1 that ignores
# SIGTERM.
task_docker network create --label "$LABEL" "$NET" >/dev/null
task_docker run --detach --init --pull never --name "$WEB" --network "$NET" --label "$LABEL" \
	--env "PAGE=$page" --entrypoint sh "$IMAGE" -c "$(responder_script)" >/dev/null || die "could not start $WEB."
task_docker run --detach --init --pull never --name "$CLIENT" --label "$LABEL" "$IMAGE" sleep infinity >/dev/null ||
	die "could not start $CLIENT."
web_id=$(task_docker container inspect --format '{{.Id}}' -- "$WEB")
printf 'web_id=%s\ntoken=%s\n' "$web_id" "$token" >"$RECORD"
chmod 0644 -- "$RECORD"
chown root:root -- "$RECORD"

# ---------------------------------------------------------------------------
# It has to be planted: the web container answers, and the client cannot get to it.
# ---------------------------------------------------------------------------

served=""
for _ in {1..40}; do
	served=$(task_docker exec "$WEB" wget -q -O- -T 2 http://127.0.0.1/ 2>/dev/null || true)
	[[ $served == "$page" ]] && break
	sleep 0.25
done
[[ $served == "$page" ]] || die "$WEB does not serve its page, so the task did not plant."

ip=$(task_docker container inspect --format '{{(index .NetworkSettings.Networks "'"$NET"'").IPAddress}}' -- "$WEB")
[[ $ip =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "$WEB has no address on $NET ('$ip'), so the task did not plant."
if got=$(task_docker exec "$CLIENT" wget -q -O- -T 3 "http://$ip/" 2>/dev/null) && [[ -n $got ]]; then
	die "$CLIENT can already reach $WEB at $ip: this docker does not isolate its bridge networks, so there is nothing for the task to plant."
fi
