#!/usr/bin/env bash
#
# Exam task net-t01 -- setup. Runs as root, through the exam runner.
#
# Plants a service that cannot start because something else has its port:
#
#   * llwl-exam-squatter.service (enabled, Restart=always) runs a tiny program
#     that binds 127.0.0.1:18080 and never answers anyone;
#   * llwl-exam-web.service runs a small web server that needs that same port.
#     Its page carries a token the server invents when it starts and also writes
#     to /run/llwl-exam-web/token, so the checker can tell the real server's
#     answer from a lookalike's. Setup starts it once, so it fails with "Address
#     already in use" and stays failed, the way it would after a boot where the
#     squatter won the race.
#
# Both programs are python3 scripts in the task's state directory (python3 is on
# every Ubuntu install, being what apt's own tooling runs on). Everything is
# recorded in the manifest before it is created, including the places
# "systemctl edit" would put a drop-in. Idempotent: from a solved task it stops
# both units, removes any drop-in or mask, writes the units back and plants
# again. It refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

SQUAT_SCRIPT=$TASKDIR/squat.py
WEB_SCRIPT=$TASKDIR/web.py
UNIT_DIR=/etc/systemd/system
UNIT_FILES=("$UNIT_DIR/$SQUATTER" "$UNIT_DIR/$WEB")
# Where an edit of these units can land besides the unit files themselves.
EDIT_PATHS=(
	"$UNIT_DIR/$SQUATTER.d"
	"$UNIT_DIR/$WEB.d"
	"/run/systemd/system/$SQUATTER"
	"/run/systemd/system/$SQUATTER.d"
	"/run/systemd/system/$WEB"
	"/run/systemd/system/$WEB.d"
)

need_linux
need_root
need_cmd systemctl
need_cmd sha256sum
need_cmd ss
need_cmd python3

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

for p in "$TASKDIR" "${UNIT_FILES[@]}" "${EDIT_PATHS[@]}"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
if [[ -L $TASKDIR ]] || { [[ -e $TASKDIR ]] && [[ ! -d $TASKDIR ]]; }; then
	die "$TASKDIR is not a plain directory. Move it aside, then start the task again."
fi
for unit in "$SQUATTER" "$WEB"; do
	fragment=$(systemctl show --property=FragmentPath --value -- "$unit" 2>/dev/null || true)
	if [[ -n $fragment && $fragment != "$UNIT_DIR/$unit" ]]; then
		die "a unit called $unit is already defined in $fragment. Remove it, then start the task again."
	fi
done

# A re-plant over a task that has run before: both units stop, and whatever the
# earlier fix put beside the unit files (a drop-in, a mask) goes. Only what this
# task recorded is removed. A port held by anything else at this point is not the
# task's squatter, and the task cannot run.
for unit in "$WEB" "$SQUATTER"; do
	systemctl stop -- "$unit" 2>/dev/null || true
	systemctl reset-failed -- "$unit" 2>/dev/null || true
done
for p in "${EDIT_PATHS[@]}" "${UNIT_FILES[@]}"; do
	if task_manifest_has path "$p" && task_path_allowed "$p" && task_parent_is_real "$p"; then
		rm -rf -- "$p"
	fi
done
held=$(listeners)
if [[ -n $held ]]; then
	die "something that is not this task is listening on port $PORT: $held. Stop it, then start the task again."
fi

# ---------------------------------------------------------------------------
# The two programs, and their units. Parents before children, so teardown
# (which walks the manifest backwards) stops each unit before its file goes and
# removes the state directory last.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"

rm -f -- "$SQUAT_SCRIPT" "$WEB_SCRIPT" "$WEB_SCRIPT.sha256"
cat >"$SQUAT_SCRIPT" <<'SQUAT'
#!/usr/bin/python3
# A listener that holds 127.0.0.1:18080 and never answers: connections queue up
# and wait. Left running by somebody's earlier test. Harmless on purpose.
import socket
import time

s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 18080))
s.listen(5)
print("llwl-exam-squatter: holding 127.0.0.1:18080", flush=True)
while True:
    time.sleep(60)
SQUAT
cat >"$WEB_SCRIPT" <<'WEB'
#!/usr/bin/python3
# The web service: answers every request with one line that carries a token it
# makes up when it starts, and keeps a copy of the token in its runtime
# directory. The port is part of the service's contract and is fixed here.
import http.server
import os
import uuid

PORT = 18080
token = uuid.uuid4().hex
with open("/run/llwl-exam-web/token", "w") as f:
    f.write(token + "\n")
os.chmod("/run/llwl-exam-web/token", 0o644)
body = ("llwl-exam-web: the page is up. token=%s\n" % token).encode()


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
print("llwl-exam-web: listening on 127.0.0.1:%d, token %s" % (PORT, token), flush=True)
server.serve_forever()
WEB
chown root:root -- "$SQUAT_SCRIPT" "$WEB_SCRIPT"
chmod 0755 -- "$SQUAT_SCRIPT" "$WEB_SCRIPT"
# The checker compares this to tell the real web server from a stand-in. Written
# beside the script, root-owned and readable, because the checker is not root.
(cd -- "$TASKDIR" && sha256sum -- web.py >web.py.sha256)
chmod 0644 -- "$WEB_SCRIPT.sha256"

for p in "${UNIT_FILES[@]}" "${EDIT_PATHS[@]}"; do
	task_claim path "$p"
done
rm -f -- "${UNIT_FILES[@]}"
cat >"$UNIT_DIR/$SQUATTER" <<UNITFILE
[Unit]
Description=LLWL exam task net-t01 leftover listener

[Service]
Type=simple
DynamicUser=yes
ExecStart=$SQUAT_SCRIPT
Restart=always
RestartSec=1

[Install]
WantedBy=multi-user.target
UNITFILE
cat >"$UNIT_DIR/$WEB" <<UNITFILE
[Unit]
Description=LLWL exam task net-t01 web service

[Service]
Type=simple
DynamicUser=yes
RuntimeDirectory=llwl-exam-web
ExecStart=$WEB_SCRIPT
Restart=no

[Install]
WantedBy=multi-user.target
UNITFILE
chown root:root -- "${UNIT_FILES[@]}"
chmod 0644 -- "${UNIT_FILES[@]}"
task_claim unit "$SQUATTER"
task_claim unit "$WEB"
systemctl daemon-reload
systemctl enable --quiet -- "$SQUATTER" "$WEB"

# ---------------------------------------------------------------------------
# The squatter first, until it holds the port; then the web service, which fails.
# ---------------------------------------------------------------------------

systemctl start -- "$SQUATTER"
held=""
for _ in {1..40}; do
	held=$(listeners)
	[[ -z $held ]] || break
	sleep 0.25
done
[[ -n $held ]] || die "$SQUATTER never got port $PORT, so there is nothing for the web service to collide with."

systemctl start -- "$WEB" || true
state=""
for _ in {1..40}; do
	state=$(systemctl show --property=ActiveState --value -- "$WEB" 2>/dev/null || true)
	[[ $state == failed ]] && break
	sleep 0.25
done
[[ $state == failed ]] || die "$WEB is '${state:-unknown}' after being started on a held port, not 'failed'; the task did not plant."
# In a variable first: grep -q ends a pipeline early and pipefail then reports
# the writer's SIGPIPE as a failure.
log=$(journalctl --unit "$WEB" --output cat --no-pager --lines 50 2>/dev/null || true)
grep -Fq "Address already in use" <<<"$log" || die "$WEB failed, but not with 'Address already in use'; the task did not plant."
