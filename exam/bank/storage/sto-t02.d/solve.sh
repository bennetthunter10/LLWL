#!/usr/bin/env bash
#
# Exam task sto-t02 -- reference solution. Runs as root.
#
# The volume group has free extents, so the logical volume can grow, and
# --resizefs grows the filesystem on it in the same step, while it is mounted.

set -euo pipefail

lvextend --resizefs --size +32M llwlexamvg/data
