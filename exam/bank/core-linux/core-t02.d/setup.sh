#!/usr/bin/env bash
#
# Exam task core-t02 -- setup. Runs as root, through the exam runner.
#
# Plants a log collector that keeps a file open after the file has been removed:
#
#   * llwl-exam-holder.service runs a small script that opens one log, writes
#     32 MiB of padding into it, and then appends a line a second for as long as
#     it lives, through that same descriptor;
#   * setup removes the log while the service has it open. The name goes, the
#     space stays allocated until the process lets go of it.
#
# Everything is recorded in the manifest before it is created, including the
# systemd drop-in directory that "systemctl edit" would make, so teardown.sh
# sweeps that too. Idempotent: from a solved task it restarts the service and
# removes the fresh log again. It refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

SPOOL=$EXAM_STATE_DIR/core-t02
LOG=$SPOOL/holder.log
SCRIPT=$SPOOL/holder.sh
UNIT=llwl-exam-holder.service
UNIT_FILE=/etc/systemd/system/$UNIT
DROPIN_DIR=$UNIT_FILE.d
PADDING=33554432

need_linux
need_root
need_cmd systemctl
need_cmd head
need_cmd stat

# claimed KIND VALUE -- did an earlier run of this task record it?
claimed() {
	local m
	m=$(task_manifest_file)
	[[ -f $m ]] && grep --quiet --line-regexp --fixed-strings -- "${EXAM_TASK_ID:-standalone} $1 $2" "$m"
}

# claim KIND VALUE -- write it down, once, before it is created.
claim() {
	claimed "$1" "$2" || task_manifest_add "$1" "$2"
}

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

for p in "$SPOOL" "$UNIT_FILE" "$DROPIN_DIR"; do
	if [[ -e $p || -L $p ]] && ! claimed path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
if [[ -L $SPOOL ]] || { [[ -e $SPOOL ]] && [[ ! -d $SPOOL ]]; }; then
	die "$SPOOL is not a plain directory. Move it aside, then start the task again."
fi
fragment=$(systemctl show --property=FragmentPath --value -- "$UNIT" 2>/dev/null || true)
if [[ -n $fragment && $fragment != "$UNIT_FILE" ]]; then
	die "a unit called $UNIT is already defined in $fragment. Remove it, then start the task again."
fi

# ---------------------------------------------------------------------------
# The collector and its unit. Parents before children, so teardown (which walks
# the manifest backwards) stops the unit, removes the unit file and last of all
# the directory.
# ---------------------------------------------------------------------------

claim path "$SPOOL"
[[ -d $SPOOL ]] || mkdir -- "$SPOOL"
chmod 0755 -- "$SPOOL"

rm -f -- "$SCRIPT"
cat >"$SCRIPT" <<'COLLECTOR'
#!/usr/bin/env bash
# The collector: opens its log once, and writes to that descriptor from then on.
set -eu

LOG=$1
exec 3>>"$LOG"
head -c 33554432 /dev/zero >&3
while :; do
	printf '%(%Y-%m-%dT%H:%M:%S%z)T collected\n' -1 >&3
	sleep 1 3>&-
done
COLLECTOR
chown root:root -- "$SCRIPT"
chmod 0755 -- "$SCRIPT"

claim path "$UNIT_FILE"
claim path "$DROPIN_DIR"
rm -f -- "$UNIT_FILE"
cat >"$UNIT_FILE" <<UNITFILE
[Unit]
Description=LLWL exam task core-t02 log collector

[Service]
Type=simple
ExecStart=/usr/bin/env bash $SCRIPT $LOG
Restart=no
UNITFILE
chown root:root -- "$UNIT_FILE"
chmod 0644 -- "$UNIT_FILE"
claim unit "$UNIT"
systemctl daemon-reload

# ---------------------------------------------------------------------------
# Start it, wait until the padding is in, then remove the log from under it.
# Stopped first and the old log removed, so that a re-plant over a solved task
# (whose collector has a live log of its own) starts from nothing and the wait
# below is for the new padding, not the old.
# ---------------------------------------------------------------------------

systemctl stop -- "$UNIT" 2>/dev/null || true
rm -f -- "$LOG"
systemctl start -- "$UNIT"

ready=no
for _ in {1..40}; do
	if [[ -f $LOG ]] && (($(stat -c '%s' -- "$LOG") >= PADDING)); then
		ready=yes
		break
	fi
	sleep 0.25
done
[[ $ready == yes ]] || die "$UNIT never finished writing its log, so there is nothing to hold open."

rm -f -- "$LOG"

held=$(deleted_files_held_open "$SPOOL" || true)
if [[ $held != *" $LOG"* ]]; then
	die "the log was removed but nothing holds it open; the task did not plant."
fi
