#!/usr/bin/env bash
#
# Exam task net-t02 -- reference solution. Runs as root.
#
# The export names a network this machine is not on. Point it at this machine,
# in the file (so it survives a restart) and then in the running server.

set -euo pipefail

file=/etc/exports.d/llwl-exam-share.exports

sed -i 's#192\.0\.2\.0/24#127.0.0.1#' "$file"
exportfs -ra
