#!/usr/bin/env bash
#
# Exam task sys-t01 -- setup. Runs as root, through the exam runner.
#
# Plants a service that was killed once and stayed dead:
#
#   * llwl-exam-flaky.service runs a small helper script, as a throwaway
#     systemd-assigned user (DynamicUser), with Restart=no;
#   * setup starts it, waits until its process is up, and kills that process
#     with SIGKILL. The unit is left "failed", the way a service looks after the
#     kernel's out-of-memory killer has had it.
#
# Everything is recorded in the manifest before it is created, including the
# places "systemctl edit" would put a drop-in (persistent and --runtime) and the
# runtime copy "systemctl edit --runtime --full" would make, so teardown sweeps
# those too. Idempotent: from a solved task it stops the unit, removes any
# drop-in, writes the unit back as it was, and kills the process again. It
# refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

TASKDIR=$EXAM_STATE_DIR/sys-t01
SCRIPT=$TASKDIR/flaky.sh
UNIT=llwl-exam-flaky.service
UNIT_FILE=/etc/systemd/system/$UNIT
# Where an edit of this unit can land besides the unit file itself.
EDIT_PATHS=(
	"$UNIT_FILE.d"
	"/run/systemd/system/$UNIT"
	"/run/systemd/system/$UNIT.d"
)

need_linux
need_root
need_cmd systemctl
need_cmd sha256sum

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

for p in "$TASKDIR" "$UNIT_FILE" "${EDIT_PATHS[@]}"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
if [[ -L $TASKDIR ]] || { [[ -e $TASKDIR ]] && [[ ! -d $TASKDIR ]]; }; then
	die "$TASKDIR is not a plain directory. Move it aside, then start the task again."
fi
fragment=$(systemctl show --property=FragmentPath --value -- "$UNIT" 2>/dev/null || true)
if [[ -n $fragment && $fragment != "$UNIT_FILE" ]]; then
	die "a unit called $UNIT is already defined in $fragment. Remove it, then start the task again."
fi

# ---------------------------------------------------------------------------
# The helper and its unit. Parents before children, so teardown (which walks the
# manifest backwards) stops the unit first, then removes the drop-ins and the
# unit file, and last of all the directory.
# ---------------------------------------------------------------------------

# A re-plant over a solved task: stop it and clear the failure counters first,
# so that what is started below is a fresh unit, and drop whatever the earlier
# fix put beside the unit file. Only what this task recorded is removed.
systemctl stop -- "$UNIT" 2>/dev/null || true
systemctl reset-failed -- "$UNIT" 2>/dev/null || true
for p in "${EDIT_PATHS[@]}"; do
	if task_manifest_has path "$p" && task_path_allowed "$p" && task_parent_is_real "$p"; then
		rm -rf -- "$p"
	fi
done

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"

rm -f -- "$SCRIPT" "$SCRIPT.sha256"
cat >"$SCRIPT" <<'HELPER'
#!/usr/bin/env bash
# The helper: does nothing useful, forever. Harmless on purpose.
set -eu

printf 'llwl-exam-flaky: up, pid %s\n' "$$"
while :; do
	sleep 5
done
HELPER
chown root:root -- "$SCRIPT"
chmod 0755 -- "$SCRIPT"
# The checker compares this to tell the helper from a stand-in. Written beside
# the script, root-owned and readable, because the checker is not root.
(cd -- "$TASKDIR" && sha256sum -- flaky.sh >flaky.sh.sha256)
chmod 0644 -- "$SCRIPT.sha256"

task_claim path "$UNIT_FILE"
for p in "${EDIT_PATHS[@]}"; do
	task_claim path "$p"
done
rm -f -- "$UNIT_FILE"
cat >"$UNIT_FILE" <<UNITFILE
[Unit]
Description=LLWL exam task sys-t01 helper

[Service]
Type=simple
DynamicUser=yes
ExecStart=/usr/bin/env bash $SCRIPT
Restart=no
UNITFILE
chown root:root -- "$UNIT_FILE"
chmod 0644 -- "$UNIT_FILE"
task_claim unit "$UNIT"
systemctl daemon-reload

# ---------------------------------------------------------------------------
# Start it, wait until its process is up, then kill that process.
# ---------------------------------------------------------------------------

systemctl start -- "$UNIT"
pid=0
for _ in {1..40}; do
	pid=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || echo 0)
	if [[ $pid =~ ^[0-9]+$ ]] && ((pid > 0)) && grep -qF -- "$SCRIPT" "/proc/$pid/cmdline" 2>/dev/null; then
		break
	fi
	pid=0
	sleep 0.25
done
((pid > 0)) || die "$UNIT never got its helper running, so there is nothing to kill."

systemctl kill --signal=KILL --kill-whom=main -- "$UNIT"
state=""
for _ in {1..40}; do
	state=$(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null || true)
	[[ $state == failed ]] && break
	sleep 0.25
done
[[ $state == failed ]] || die "$UNIT is '${state:-unknown}' after its process was killed, not 'failed'; the task did not plant."
