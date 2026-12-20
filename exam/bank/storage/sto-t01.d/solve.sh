#!/usr/bin/env bash
#
# Exam task sto-t01 -- reference solution. Runs as root.
#
# Adds nofail to the options of the one entry for the archive mount point. The
# disk stays listed, with the same device and mount point, and is still mounted
# at boot when it is present.

set -euo pipefail

sed -i '\|[[:space:]]/mnt/llwl-exam-archive[[:space:]]| s/\bdefaults\b/defaults,nofail/' /etc/fstab
