#!/usr/bin/env bash
#
# Exam task auth-t01 -- reference solution. Runs as root.
#
# Writes the rule the way visudo would insist on: parsed before it is installed,
# mode 0440 root:root, and granting exactly one command with its argument
# spelled the way it is typed.

set -euo pipefail

DROPIN=/etc/sudoers.d/llwl-exam-ops
tmp=$(mktemp)
trap 'rm -f -- "$tmp"' EXIT

cat >"$tmp" <<'RULE'
# On-call: llwl-exam-ops may restart the demo service, and nothing else.
llwl-exam-ops ALL=(root) NOPASSWD: /usr/bin/systemctl restart llwl-exam-demo.service
RULE
visudo --check --file "$tmp"
install -m 0440 -o root -g root -- "$tmp" "$DROPIN"
