#!/usr/bin/env bash
#
# Exam task sys-t01 -- reference solution. Runs as root.
#
# Gives the unit a restart policy in a drop-in, the way "systemctl edit" would,
# then starts it, since it is dead. on-failure reacts to a process killed by a
# signal, and RestartSec stays well inside the ten seconds allowed.

set -euo pipefail

DROPIN_DIR=/etc/systemd/system/llwl-exam-flaky.service.d

mkdir -p -- "$DROPIN_DIR"
cat >"$DROPIN_DIR/override.conf" <<'DROPIN'
[Service]
Restart=on-failure
RestartSec=1
DROPIN
systemctl daemon-reload
systemctl start llwl-exam-flaky.service
