#!/usr/bin/env bash
#
# Exam task core-t02 -- reference solution. Runs as root.
#
# The collector holds a file that has been deleted. Restarting it makes it close
# that one and open a fresh log, which gives the space back and keeps the
# service running.

set -euo pipefail

systemctl restart llwl-exam-holder.service
