#!/usr/bin/env bash
#
# Exam task con-t02 -- reference solution. Runs as root.
#
# The client sits on the default bridge and the web container on llwl-exam-net,
# and two bridge networks are isolated from each other. Putting the client on the
# web container's network makes the web container reachable, by address and by name.

set -euo pipefail

docker network connect llwl-exam-net llwl-exam-client
