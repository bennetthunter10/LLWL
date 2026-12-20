#!/usr/bin/env bash
#
# Exam task net-t01 -- teardown. Runs as root, through the exam runner.
#
# The manifest lists the state directory (the two programs), both unit files,
# the places a drop-in or a runtime copy could have been put, and both units.
# Walking it backwards disables and stops each unit (the standard teardown copes
# with a unit file the learner deleted while the unit ran, and with one they
# masked: a mask is a link at the unit file's own path, which is on the list),
# then removes the files. A squatter with Restart=always would be a surprise
# here, so afterwards this removes the boot links a deleted unit file leaves
# dangling, and checks that neither unit, and nothing in their control groups, is
# left listening. Whatever else holds the port is not the
# task's: it is named and left alone.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

need_linux
need_root

rc=0
task_teardown_standard || rc=$?

# "systemctl disable" removes the links that make a unit start at boot, but only
# for a unit it can still find. A learner who deleted a unit file left those links
# dangling (the squatter is enabled from the start), and nothing else would ever
# remove them. They are symlinks named exactly like one of this task's units, in
# the .wants/ and .requires/ directories of /etc/systemd/system; only those.
swept=0
for unit in "$SQUATTER" "$WEB"; do
	for link in /etc/systemd/system/*.wants/"$unit" /etc/systemd/system/*.requires/"$unit"; do
		[[ -L $link ]] || continue
		info "removing the leftover link $link"
		rm -f -- "$link"
		swept=1
	done
done
if ((swept)); then
	systemctl daemon-reload >/dev/null 2>&1 || warn "systemctl daemon-reload failed"
fi

for unit in "$SQUATTER" "$WEB"; do
	state=$(systemctl show --property=ActiveState --value -- "$unit" 2>/dev/null || true)
	case $state in
	'' | inactive) ;;
	*)
		warn "$unit is still '$state' after teardown."
		rc=1
		;;
	esac
done

for pid in $(listener_pids); do
	if ours "$pid"; then
		warn "pid $pid, from one of this task's units, is still listening on port $PORT."
		rc=1
	else
		warn "left alone: pid $pid ($(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null || true)) is listening on port $PORT; it is not this task's."
	fi
done

exit "$rc"
