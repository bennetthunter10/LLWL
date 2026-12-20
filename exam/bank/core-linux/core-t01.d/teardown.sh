#!/usr/bin/env bash
#
# Exam task core-t01 -- teardown. Runs as root, through the exam runner.
#
# Everything this task made is in the manifest: the group, the two accounts (and
# with them their private groups) and the directory. The standard teardown knows
# how to remove all of that, and it copes with a setup that only got part way.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

need_linux
need_root

task_teardown_standard
