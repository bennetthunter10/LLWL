#!/usr/bin/env bash
#
# Exam task auth-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it asks sudo what the account may run, and then has the account
# do it. Granting ALL, or systemctl with a wildcard, passes the first question
# and fails the list of things the account must NOT be able to run. Deleting the
# rule fails the first one. A file that does not parse fails visudo.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"

OPS=llwl-exam-ops
UNIT=llwl-exam-demo.service
OTHER=llwl-exam-other.service
DROPIN=/etc/sudoers.d/llwl-exam-ops

need_linux
need_cmd systemctl
need_cmd visudo
refuse_root

# Asking what another account may do needs sudo, and so does visudo.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to ask sudo about another account, so it needs sudo once."
	sudo -v || die "no sudo available -- if you have just edited a sudoers file, check it with: sudo visudo -c"
fi
SYSTEMCTL=$(command -v systemctl)

section "sudo for $OPS"

# --- the configuration -------------------------------------------------------

if sudo -n visudo --check --quiet >/dev/null 2>&1; then
	pass "visudo -c finds nothing wrong with sudo's configuration"
else
	fail "visudo -c reports a problem: $(sudo -n visudo --check 2>&1 | grep -v 'parsed OK' | head -n 1)"
fi

if ! user_exists "$OPS"; then
	fail "there is no account called $OPS any more"
	finish || exit 1
fi

if sudo -n grep -Eq '^[[:space:]]*[^#[:space:]]' "$DROPIN" 2>/dev/null; then
	pass "the rule is still in $DROPIN"
else
	fail "$DROPIN is missing or has no rule in it (only blank lines and comments); the rule belongs there"
fi

# --- what it may do ----------------------------------------------------------

allowed=no
if sudo_permits "$OPS" "$SYSTEMCTL" restart "$UNIT"; then
	pass "sudo allows $OPS to run: systemctl restart $UNIT"
	allowed=yes
else
	fail "sudo does not allow $OPS to run: systemctl restart $UNIT"
fi

# Each of these is a thing a rule that is too wide would allow. Asked of sudo,
# never run: one of them is a shell.
denied() {
	if sudo_permits "$OPS" "$@"; then
		fail "sudo also allows $OPS to run: $*"
	else
		pass "sudo does not allow $OPS to run: $*"
	fi
}
denied /bin/bash
denied /usr/bin/id
denied "$SYSTEMCTL" restart "$OTHER"
denied "$SYSTEMCTL" stop "$UNIT"
denied "$SYSTEMCTL" restart "$UNIT" "$OTHER"
denied "$SYSTEMCTL"

# --- the real thing ----------------------------------------------------------

# What sudo says it would allow is a claim; the restart is the proof. The new
# main PID shows that it really restarted rather than was already running.
if [[ $allowed == yes ]]; then
	before=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
	if as_user "$OPS" sudo -n "$SYSTEMCTL" restart "$UNIT" >/dev/null 2>&1; then
		after=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
		if systemctl is-active --quiet -- "$UNIT" && [[ $after =~ ^[0-9]+$ ]] && ((after > 0)) && [[ $after != "$before" ]]; then
			pass "$OPS really restarted $UNIT"
		else
			fail "$OPS ran the restart, but $UNIT is not running with a new process"
		fi
	else
		fail "$OPS tried to restart $UNIT with sudo and was refused or asked for a password"
	fi
fi

finish
