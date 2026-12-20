#!/usr/bin/env bash
#
# Exam task sys-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it does not read the unit file for a Restart= line. It kills the
# service's main process, twice, and waits to see whether a NEW process turns
# up, and whether that process is the original helper. Restart=no and
# Restart=on-success fail (a signal is neither), and so does a replacement
# command: the process that comes back has to be the helper script, unmodified.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"

TASKDIR=${EXAM_STATE_DIR:-/var/lib/llwl-exam}/sys-t01
SCRIPT=$TASKDIR/flaky.sh
UNIT=llwl-exam-flaky.service
# How long a replacement may take. The question allows ten seconds; there is a
# second of grace on top, so that a restart delay of exactly ten seconds, plus
# the time systemd and this loop take, is not a coin toss. Polled four times a
# second.
WAIT_POLLS=44

need_linux
need_cmd systemctl
need_cmd sha256sum
refuse_root

# Killing a service's process needs root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to signal a system service, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

section "keeping $UNIT running"

main_pid() {
	local p
	p=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
	[[ $p =~ ^[0-9]+$ ]] || p=0
	printf '%s\n' "$p"
}

# runs_helper PID -- is PID the helper script, run by a shell? Three tests, so
# that no stand-in for the script gets through (an executable that is not a
# shell is refused at once; anything else is retried for a few seconds):
#   * the executable behind the process (root can read the link; the learner
#     cannot, for a service's process) is bash, dash or sh, so "tail -f <script>"
#     and "cat <script>" are out however the arguments look;
#   * the script is the LAST argument and there are at most three, so a command
#     that merely mentions the path (bash -c 'sleep infinity # the path') is out;
#   * the process said so itself: the script's first act is to print
#     "llwl-exam-flaky: up, pid <its own pid>", which only the real script does,
#     and the journal has it for this pid.
runs_helper() {
	local -a args
	local a exe n i log
	# Tried for a few seconds: systemd reports the new main PID a moment before
	# the process has exec'd the script, and until then its cmdline is systemd's.
	for ((i = 0; i < 10; i++)); do
		args=()
		while IFS= read -r a || [[ -n $a ]]; do
			args[${#args[@]}]=$a
		done < <(tr '\0' '\n' <"/proc/$1/cmdline" 2>/dev/null || true)
		n=${#args[@]}
		if ((n >= 1 && n <= 3)) && [[ ${args[n - 1]} == "$SCRIPT" ]]; then
			exe=$(sudo -n readlink -- "/proc/$1/exe" 2>/dev/null || true)
			case ${exe##*/} in
			bash | dash | sh)
				log=$(sudo -n journalctl --unit "$UNIT" --output cat --no-pager --lines 300 2>/dev/null || true)
				if grep -Fxq -- "llwl-exam-flaky: up, pid $1" <<<"$log"; then
					return 0
				fi
				;;
			*) return 1 ;;
			esac
		fi
		sleep 0.5
	done
	return 1
}

# --- is there something to test ----------------------------------------------

load=$(systemctl show --property=LoadState --value -- "$UNIT" 2>/dev/null || true)
if [[ $load == loaded ]]; then
	pass "$UNIT is a loaded unit"
else
	fail "$UNIT is not a loaded unit any more (it is ${load:-unknown})"
	finish || exit 1
fi

# The helper must be the original: its checksum was written at setup.
if (cd -- "$TASKDIR" && sha256sum --check --status flaky.sh.sha256) 2>/dev/null; then
	pass "the helper script $SCRIPT is unchanged"
else
	fail "the helper script $SCRIPT has been changed or removed"
fi

active=$(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null || true)
pid=$(main_pid)
if [[ $active == active ]] && ((pid > 0)); then
	pass "$UNIT is running (pid $pid)"
else
	fail "$UNIT is not running (it is ${active:-unknown}); it has to be running when you are done"
	finish || exit 1
fi
if runs_helper "$pid"; then
	pass "pid $pid is the helper script"
else
	fail "pid $pid is not running $SCRIPT"
fi

# --- kill it, twice ----------------------------------------------------------

# One round: signal the main process, then wait for a different process, in an
# active unit, running the helper. Twice, because one lucky restart is not a
# policy; two stay inside the default start limit (5 starts in 10 seconds).
for round in 1 2; do
	old=$(main_pid)
	if ((old == 0)); then
		fail "round $round: $UNIT has no main process to kill"
		break
	fi
	if ! sudo -n systemctl kill --signal=KILL --kill-whom=main -- "$UNIT" 2>/dev/null; then
		fail "round $round: could not signal $UNIT"
		break
	fi
	new=0
	for ((i = 0; i < WAIT_POLLS; i++)); do
		sleep 0.25
		cur=$(main_pid)
		if ((cur > 0 && cur != old)) && [[ $(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null) == active ]]; then
			new=$cur
			break
		fi
	done
	if ((new == 0)); then
		state=$(systemctl show --property=ActiveState,Result --value -- "$UNIT" 2>/dev/null | tr '\n' ' ' || true)
		fail "round $round: pid $old was killed and no new process was running within about 10 seconds ($UNIT: ${state:-unknown})"
		break
	fi
	if runs_helper "$new"; then
		pass "round $round: pid $old was killed and the helper was running again as pid $new"
	else
		fail "round $round: pid $new is running, but it is not $SCRIPT"
		break
	fi
done

finish
