#!/usr/bin/env bash
#
# Exam task net-t01 -- reference solution. Runs as root.
#
# Something other than the web service holds the port, and it is a service of its
# own with Restart=always, so killing its process only brings it back. Stopping
# and disabling the unit frees the port for good; then the web service can start.

set -euo pipefail

systemctl disable --now llwl-exam-squatter.service
systemctl start llwl-exam-web.service
for _ in {1..40}; do
	held=$(ss -Hltn 'sport = :18080')
	[[ -z $held ]] || break
	sleep 0.25
done
