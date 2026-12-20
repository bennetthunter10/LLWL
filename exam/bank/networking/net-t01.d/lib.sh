# shellcheck shell=bash
#
# Names and probes for exam task net-t01. Source this file, don't execute it.
# Setup, teardown and the checker agree on the names, and the checker and the
# teardown ask the same question about who is listening on the port.

STATE=${EXAM_STATE_DIR:-/var/lib/llwl-exam}
TASKDIR=$STATE/net-t01
PORT=18080
SQUATTER=llwl-exam-squatter.service
WEB=llwl-exam-web.service

# NET_PRIV -- a command to put in front of ss, set by a caller that is not root
# (the checker sets it to sudo -n): a process's pid is only shown to its owner
# and to root.
NET_PRIV=()

# listeners -- every listening socket on PORT, any address, as ss prints it with
# the owning processes.
listeners() {
	${NET_PRIV[@]+"${NET_PRIV[@]}"} ss -Hltnp "sport = :$PORT" 2>/dev/null || true
}

# listener_pids -- the pid of every process listening on PORT, one per line.
listener_pids() {
	local out
	out=$(listeners)
	grep -o 'pid=[0-9]*' <<<"$out" | cut -d= -f2 | sort -u || true
}

# in_unit PID UNIT -- is PID in UNIT's control group? Asked of the kernel's own
# record (/proc/PID/cgroup), which says which unit really started the process,
# whatever its command line looks like. The unit name must be a whole path
# component: "/llwl-exam-web.service" at the end of the line or followed by a
# slash (a unit's own cgroup, or one below it), not a longer name that merely
# starts with it. Its dots are escaped for the regex.
in_unit() {
	local name=${2//./\\.}
	grep -Eq -- "/$name(/|\$)" "/proc/$1/cgroup" 2>/dev/null
}

# web_script_unchanged -- is the web server's script the one setup wrote?
web_script_unchanged() {
	(cd -- "$TASKDIR" && sha256sum --check --status web.py.sha256) 2>/dev/null
}

# ours PID -- is PID in the control group of either of this task's units?
ours() {
	in_unit "$1" "$SQUATTER" || in_unit "$1" "$WEB"
}
