#!/usr/bin/env bash
#
# Exam task mon-t01 -- reference solution. Runs as root.
#
# The journal line names the file the job could not read. The data is in the
# same directory under the name input.csv, so the environment file is what is
# wrong: point it at the real file, then run the job.

set -euo pipefail

ENVFILE=/etc/llwl-exam-report.env

sed -i 's|/inputs\.csv$|/input.csv|' "$ENVFILE"
systemctl start llwl-exam-report.service
