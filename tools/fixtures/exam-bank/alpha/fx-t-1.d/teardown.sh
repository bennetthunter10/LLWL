#!/usr/bin/env bash
#
# Fixture task teardown. Runs as root.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../../exam/lib/task-common.sh
source "$HERE/../../../../../exam/lib/task-common.sh"

need_linux
need_root

task_teardown_standard
