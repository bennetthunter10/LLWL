#!/usr/bin/env bash
#
# Exam task sys-t02 -- reference solution. Runs as root.
#
# Writes the setting where the boot-time loader reads it, then loads everything
# the way that loader would, which also proves the file parses.

set -euo pipefail

printf 'vm.swappiness = 10\n' >/etc/sysctl.d/llwl-exam-swappiness.conf
sysctl --system >/dev/null
