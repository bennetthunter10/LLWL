#!/usr/bin/env bash
#
# Exam task core-t02 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the directory, the unit file, the drop-in directory that
# "systemctl edit" would have made, and the unit. Walking it backwards stops the
# unit first (which closes the deleted file, so the space comes back), then
# removes what it ran from. The standard teardown knows how, and copes with a
# setup that only got part way.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

need_linux
need_root

task_teardown_standard
