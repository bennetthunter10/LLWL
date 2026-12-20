#!/usr/bin/env bash
#
# Exam task con-t01 -- reference solution. Runs as root.
#
# The build stops at the COPY line: it names Hello.sh, and the file in the context
# is hello.sh. Correct the name in the Dockerfile and build it.

set -euo pipefail

BUILD=/var/lib/llwl-exam/con-t01/build

sed -i 's/^COPY Hello\.sh /COPY hello.sh /' "$BUILD/Dockerfile"
docker build --tag llwl-exam-con-t01:fixed "$BUILD"
