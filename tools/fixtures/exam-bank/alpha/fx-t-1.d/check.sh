#!/usr/bin/env bash
#
# Fixture task checker. Run as yourself, not with sudo.
#
# Behavioural: it does not read the mode, it tries to read the file.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../../exercises/lib/common.sh
source "$HERE/../../../../../exercises/lib/common.sh"

need_linux
refuse_root

FILE=/var/lib/llwl-exam/fx1/file

section "fixture task"

[[ -e $FILE ]] || die "$FILE is missing -- plant the task with:  sudo $HERE/setup.sh"

if head -c 1 -- "$FILE" >/dev/null 2>&1; then
	pass "$FILE can be read by $(id -un)"
else
	fail "$FILE cannot be read by $(id -un) (permission denied)"
fi

finish
