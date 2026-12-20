#!/usr/bin/env bash
#
# Exam task net-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it asks the port, and then asks who answered. The page has to come
# back from the real web service, not from something that looks like it:
#
#   * the page carries a token the server made up when it started, and left in
#     its runtime directory; a lookalike that serves the right sentence does not
#     know the token;
#   * the process listening on the port must be in the control group of
#     llwl-exam-web.service (the kernel's record of which unit started it), that
#     unit's command must be the original script and nothing else, and the
#     script's checksum must be the one written at setup. Another listener, a
#     copy of the script started by hand or under another unit, a forwarder in
#     front of another port, a changed port or a changed command all fail here;
#   * the other service must be stopped for good: not running (a killed process
#     that systemd restarts is running again a second later) and not enabled (it
#     would take the port again at the next boot). Masking or removing it is fine.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

SCRIPT=$TASKDIR/web.py

need_linux
need_cmd systemctl
need_cmd curl
need_cmd ss
need_cmd sha256sum
refuse_root

# Another user's processes are only named to root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to see which process is listening on a port, so it needs sudo once."
	sudo -v || die "no sudo available"
fi
NET_PRIV=(sudo -n)

show() { systemctl show --property="$1" --value -- "$2" 2>/dev/null || true; }

section "$WEB on port $PORT"

# --- is it still the same service ---------------------------------------------

load=$(show LoadState "$WEB")
if [[ $load == loaded ]]; then
	pass "$WEB is a loaded unit"
else
	fail "$WEB is not a loaded unit any more (it is ${load:-unknown})"
	finish || exit 1
fi

# The unit must run the script and nothing else: ExecStart's argument vector, as
# systemd parsed it, is the script alone, and there is one ExecStart. (Into a
# variable first: grep -q in a pipeline can make the writer die of SIGPIPE.)
execstart=$(show ExecStart "$WEB")
argv_re='argv\[\]=([^;]*) ; ignore_errors='
entries=$(grep -o 'argv\[\]=' <<<"$execstart" | wc -l | tr -d ' ' || true)
argv=""
if [[ $execstart =~ $argv_re ]]; then argv=${BASH_REMATCH[1]}; fi
if [[ $argv == "$SCRIPT" && $entries == 1 ]]; then
	pass "$WEB still runs $SCRIPT"
else
	fail "$WEB does not run $SCRIPT, and only that, any more"
fi
if web_script_unchanged; then
	pass "the web server's script is unchanged"
else
	fail "the web server's script $SCRIPT has been changed or removed"
fi

active=$(show ActiveState "$WEB")
mainpid=$(show MainPID "$WEB")
[[ $mainpid =~ ^[0-9]+$ ]] || mainpid=0
if [[ $active == active ]] && ((mainpid > 0)); then
	pass "$WEB is running (pid $mainpid)"
else
	fail "$WEB is not running (it is ${active:-unknown})"
fi

# --- what answers on the port --------------------------------------------------

# A server that has only just been started may need a moment; one that holds the
# port and never answers must not make this wait for ever, so five seconds in all.
body=""
deadline=$((SECONDS + 5))
while ((SECONDS < deadline)); do
	if body=$(curl --silent --show-error --fail --connect-timeout 1 --max-time 2 "http://127.0.0.1:$PORT/" 2>/dev/null); then break; fi
	body=""
	sleep 0.25
done
token=$(cat -- "/run/llwl-exam-web/token" 2>/dev/null || true)
page_re='^llwl-exam-web: the page is up\. token=([0-9a-f]{32})$'
if [[ -z $body ]]; then
	fail "nothing answers a request to http://127.0.0.1:$PORT/"
elif [[ $body =~ $page_re && -n $token && ${BASH_REMATCH[1]} == "$token" ]]; then
	pass "http://127.0.0.1:$PORT/ returns the web service's page"
else
	fail "http://127.0.0.1:$PORT/ answers, but not with the page of $WEB (got: ${body:0:60})"
fi

pids=$(listener_pids)
if [[ -z $pids ]]; then
	fail "nothing is listening on port $PORT"
else
	other=""
	for pid in $pids; do
		if ! in_unit "$pid" "$WEB"; then other+="$pid "; fi
	done
	if [[ -z $other ]]; then
		pass "everything listening on port $PORT belongs to $WEB"
	else
		fail "something other than $WEB is listening on port $PORT (pid ${other% })"
	fi
fi

# --- the other service ---------------------------------------------------------

sq_load=$(show LoadState "$SQUATTER")
sq_active=$(show ActiveState "$SQUATTER")
sq_file=$(show UnitFileState "$SQUATTER")
case $sq_active in
active | activating | reloading | deactivating)
	fail "$SQUATTER is still running ($sq_active): systemd keeps it up"
	;;
*)
	pass "$SQUATTER is not running"
	;;
esac
case "$sq_load:$sq_file" in
*:enabled | *:enabled-runtime | *:linked | *:linked-runtime | *:alias)
	fail "$SQUATTER is set to start at boot, so it would take the port again"
	;;
*)
	pass "$SQUATTER will not start at boot"
	;;
esac

finish
