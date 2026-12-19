#!/usr/bin/env bash
#
# Fixture task: plant a file nobody can read. Runs as root.
#
# Re-running it over a solved task breaks it again, so the harness can prove the
# check goes red a second time.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../../exam/lib/task-common.sh
source "$HERE/../../../../../exam/lib/task-common.sh"

need_linux
need_root

DIR=/var/lib/llwl-exam/fx1

# Recorded before it is created, and once: a re-plant finds the directory
# already there and has nothing new to write down.
if [[ ! -d $DIR ]]; then
	task_manifest_add path "$DIR"
	mkdir -p -- "$DIR"
fi
printf 'fixture\n' >"$DIR/file"
chown root:root "$DIR/file"
chmod 000 "$DIR/file"
