#!/usr/bin/env bash
#
# Exam task core-t02 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it asks the kernel which deleted files are still held open under
# the task's directory and how big they are, asks systemd about the collector,
# and watches whether the collector is still writing. Stopping, masking or
# deleting the unit gets the space back and fails the second and third questions.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"

SPOOL=${EXAM_STATE_DIR:-/var/lib/llwl-exam}/core-t02
UNIT=llwl-exam-holder.service
# A deleted file smaller than this is not holding space worth the name. Truncating
# the file through /proc/<pid>/fd/N is a legitimate emergency fix.
MIN_HELD=1048576

need_linux
need_cmd systemctl
refuse_root

# Other people's descriptors need root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to look at other processes' open files, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

# held_bytes PID PATH -- size of the deleted file PATH that PID holds open.
held_bytes() {
	sudo -n bash -c '
		for fd in /proc/"$1"/fd/*; do
			[[ $(readlink -- "$fd" 2>/dev/null) == "$2 (deleted)" ]] || continue
			stat -L -c %s -- "$fd"
			exit 0
		done
		echo 0
	' _ "$1" "$2"
}

# spool_bytes PID -- total size of every file under the spool that PID has open.
spool_bytes() {
	sudo -n bash -c '
		total=0
		for fd in /proc/"$1"/fd/*; do
			target=$(readlink -- "$fd" 2>/dev/null) || continue
			target=${target% (deleted)}
			[[ $target == "$2"/* ]] || continue
			total=$((total + $(stat -L -c %s -- "$fd" 2>/dev/null || echo 0)))
		done
		echo "$total"
	' _ "$1" "$2"
}

section "the space under $SPOOL"

# --- the unit ----------------------------------------------------------------

load=$(systemctl show --property=LoadState --value -- "$UNIT" 2>/dev/null || true)
active=$(systemctl show --property=ActiveState --value -- "$UNIT" 2>/dev/null || true)
if [[ $load == loaded ]]; then
	pass "$UNIT is still a loaded unit"
else
	fail "$UNIT is not a loaded unit any more (it is ${load:-unknown})"
fi
if [[ $active == active ]]; then
	pass "$UNIT is running"
else
	fail "$UNIT is not running (it is ${active:-unknown}); the collector has to keep collecting"
fi

# --- the space ---------------------------------------------------------------

held_state=0
held=$(deleted_files_held_open "$SPOOL") || held_state=$?
if ((held_state == 2)); then
	fail "could not look for deleted files held open under $SPOOL (no sudo ticket)"
else
	stuck=0
	if ((held_state == 0)); then
		while read -r pid comm path; do
			[[ $path == "$SPOOL"/* ]] || continue
			size=$(held_bytes "$pid" "$path" || echo 0)
			if ((size >= MIN_HELD)); then
				fail "process $pid ($comm) still holds a deleted file open under $SPOOL: $path, $size bytes"
				stuck=1
			fi
		done <<<"$held"
	fi
	if ((stuck == 0)); then
		pass "no deleted file of any size is holding space under $SPOOL"
	fi
fi

# --- the work ----------------------------------------------------------------

# The unit being up is not the same as it doing anything: a unit rewritten to
# run something else would pass both questions above.
pid=$(systemctl show --property=MainPID --value -- "$UNIT" 2>/dev/null || true)
if [[ $pid =~ ^[0-9]+$ ]] && ((pid > 0)); then
	before=$(spool_bytes "$pid" "$SPOOL")
	sleep 2
	after=$(spool_bytes "$pid" "$SPOOL")
	if ((after > before)); then
		pass "$UNIT is still writing under $SPOOL"
	else
		fail "$UNIT is not writing anything under $SPOOL"
	fi
else
	fail "$UNIT has no running process, so nothing is being written under $SPOOL"
fi

finish
