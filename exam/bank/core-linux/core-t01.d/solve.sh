#!/usr/bin/env bash
#
# Exam task core-t01 -- reference solution. Runs as root.
#
# The setgid bit makes a new file take the directory's group instead of its
# creator's primary group. Mode 2770 keeps everyone outside the team out.

set -euo pipefail

chmod 2770 /srv/llwl-exam-team
