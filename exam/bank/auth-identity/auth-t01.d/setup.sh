#!/usr/bin/env bash
#
# Exam task auth-t01 -- setup. Runs as root, through the exam runner.
#
# Plants an on-call account whose sudo rule does not work:
#
#   * llwl-exam-ops, an account with no password and no login shell;
#   * llwl-exam-demo.service, a unit that just sleeps, for it to restart;
#   * /etc/sudoers.d/llwl-exam-ops, mode 0440 root:root, with two defects: a
#     missing colon after NOPASSWD, which is a syntax error, and a command
#     argument without the ".service" suffix, which would never match.
#
# A syntax error in a sudoers drop-in must not lock the machine's sudo, because
# the person taking the task has no root shell and fixing the file takes sudo.
# Sudo 1.9 only skips the file and complains. That is checked after the file is
# written, and the file is removed again if this machine's sudo is stricter.
#
# Everything is recorded in the manifest before it is created. Idempotent: from
# a solved task it writes the broken drop-in again. It refuses to touch anything
# it did not make, and it never edits /etc/sudoers itself.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

OPS=llwl-exam-ops
UNIT=llwl-exam-demo.service
UNIT_FILE=/etc/systemd/system/$UNIT
DROPIN=/etc/sudoers.d/llwl-exam-ops

need_linux
need_root
need_cmd systemctl
need_cmd useradd
need_cmd visudo
need_cmd sudo

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

if getent passwd "$OPS" >/dev/null && ! task_manifest_has user "$OPS"; then
	die "an account named $OPS already exists and this task did not create it. Rename or remove it, then start the task again."
fi
if getent group "$OPS" >/dev/null && ! getent passwd "$OPS" >/dev/null && ! task_manifest_has group "$OPS"; then
	die "a group named $OPS already exists. Rename or remove it, then start the task again."
fi
for p in "$UNIT_FILE" "$DROPIN"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
fragment=$(systemctl show --property=FragmentPath --value -- "$UNIT" 2>/dev/null || true)
if [[ -n $fragment && $fragment != "$UNIT_FILE" ]]; then
	die "a unit called $UNIT is already defined in $fragment. Remove it, then start the task again."
fi

# ---------------------------------------------------------------------------
# The account and the unit it is supposed to restart.
# ---------------------------------------------------------------------------

# The account's own group is recorded first, so teardown (which walks the
# manifest backwards) removes the account and then, if userdel did not already,
# the group.
task_claim group "$OPS"
task_claim user "$OPS"
if ! getent passwd "$OPS" >/dev/null; then
	# The private group is made with the account, unless one is left from an
	# account this task made earlier (task_manifest_has vouched for it).
	if getent group "$OPS" >/dev/null; then group_arg=(--gid "$OPS"); else group_arg=(--user-group); fi
	useradd \
		"${group_arg[@]}" \
		--no-create-home \
		--home-dir /nonexistent \
		--shell /usr/sbin/nologin \
		--comment "LLWL exam task account" \
		-- "$OPS"
fi

task_claim path "$UNIT_FILE"
rm -f -- "$UNIT_FILE"
cat >"$UNIT_FILE" <<'UNITFILE'
[Unit]
Description=LLWL exam task auth-t01 demo service

[Service]
Type=simple
ExecStart=/usr/bin/sleep infinity
Restart=no
UNITFILE
chown root:root -- "$UNIT_FILE"
chmod 0644 -- "$UNIT_FILE"
task_claim unit "$UNIT"
systemctl daemon-reload
systemctl restart -- "$UNIT"

# ---------------------------------------------------------------------------
# The broken drop-in. Created with a restrictive umask so that it is never,
# even for a moment, readable by anyone it should not be, then given the mode
# sudo wants. Removed first, so that a symlink left there is not written through.
# ---------------------------------------------------------------------------

task_claim path "$DROPIN"
rm -f -- "$DROPIN"
(
	umask 0277
	cat >"$DROPIN" <<'DROPIN_BODY'
# On-call: llwl-exam-ops may restart the demo service, and nothing else.
llwl-exam-ops ALL=(root) NOPASSWD /usr/bin/systemctl restart llwl-exam-demo
DROPIN_BODY
)
chown root:root -- "$DROPIN"
chmod 0440 -- "$DROPIN"

# Sudo must still work for root with that file in place.
if ! sudo -n true >/dev/null 2>&1; then
	rm -f -- "$DROPIN"
	die "this machine's sudo refuses to run at all while $DROPIN has a syntax error, which would leave the person taking the task with no way to fix it. The drop-in has been removed again; the task cannot run here."
fi
