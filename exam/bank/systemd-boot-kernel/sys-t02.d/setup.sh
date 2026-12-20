#!/usr/bin/env bash
#
# Exam task sys-t02 -- setup. Runs as root, through the exam runner.
#
# Plants a kernel setting that was changed at runtime and never written down:
#
#   * vm.swappiness is set to 10 with "sysctl -w", and no file anywhere sets it,
#     so the next boot would bring back the default.
#
# vm.swappiness belongs to the kernel, not to the machine: machines that share
# a kernel share it, and nothing about a machine's files brings it back. So the
# value it had is written into the manifest, as a note, BEFORE it is changed, and
# teardown puts it back from there. A re-plant over a solved task finds the note
# already in the manifest and keeps it, because by then the value read is the
# task's own 10, not the original.
#
# The one file the task may create is /etc/sysctl.d/llwl-exam-swappiness.conf,
# recorded here so teardown removes it. It has to be named llwl-exam-*, which the
# manifest allow-list demands, and a name starting with an "l" sorts after the
# distribution's numbered files, so nothing the machine ships overrides it.
# Idempotent. It refuses to touch anything it did not make, and refuses to plant
# when something already sets vm.swappiness on disk, because then there would be
# nothing to find.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

KEY=vm.swappiness
PROC=/proc/sys/vm/swappiness
TARGET=10
CONF=/etc/sysctl.d/llwl-exam-swappiness.conf
NOTE=swappiness-original=

need_linux
need_root
need_cmd sysctl
need_cmd awk

# files_setting_key -- every sysctl configuration file that sets vm.swappiness,
# one per line. The directories systemd-sysctl and "sysctl --system" read.
files_setting_key() {
	local f
	for f in /etc/sysctl.conf /etc/sysctl.d/*.conf /run/sysctl.d/*.conf \
		/usr/local/lib/sysctl.d/*.conf /usr/lib/sysctl.d/*.conf /lib/sysctl.d/*.conf; do
		[[ -f $f ]] || continue
		if grep -Eqs '^[[:space:]]*vm[./]swappiness[[:space:]]*=' -- "$f"; then
			printf '%s\n' "$f"
		fi
	done
}

# recorded_original -- the value this task's note holds, or nothing. Read only
# from a manifest that is trusted.
recorded_original() {
	local m
	m=$(task_manifest_file)
	[[ -f $m ]] || return 0
	task_manifest_trusted "$m" || return 0
	awk -v id="${EXAM_TASK_ID:-standalone}" -v pre="$NOTE" '
		$1 == id && $2 == "note" && index($3, pre) == 1 && substr($3, length(pre) + 1) ~ /^[0-9]+$/ {
			v = substr($3, length(pre) + 1)
		}
		END { if (v != "") print v }
	' "$m"
}

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is changed.
# ---------------------------------------------------------------------------

if [[ -e $CONF || -L $CONF ]] && ! task_manifest_has path "$CONF"; then
	die "$CONF already exists and this task did not create it. Move it aside, then start the task again."
fi
# A re-plant over a solved task: the file the earlier fix wrote goes first.
if task_manifest_has path "$CONF" && task_path_allowed "$CONF" && task_parent_is_real "$CONF"; then
	rm -f -- "$CONF"
fi
others=$(files_setting_key)
if [[ -n $others ]]; then
	die "vm.swappiness is already set on disk in: $(tr '\n' ' ' <<<"$others"). There would be nothing to fix, so the task cannot run on this machine."
fi

# ---------------------------------------------------------------------------
# The original value, on record before the kernel is touched.
# ---------------------------------------------------------------------------

original=$(recorded_original)
if [[ -z $original ]]; then
	original=$(<"$PROC")
	[[ $original =~ ^[0-9]+$ ]] || die "could not read the current $KEY from $PROC (got '$original')."
	if ((original == TARGET)); then
		die "$KEY is already $TARGET on this machine, so a boot would not change it and there is nothing to fix. The task cannot run here."
	fi
	task_manifest_add note "$NOTE$original"
fi

task_claim path "$CONF"
sysctl -w "$KEY=$TARGET" >/dev/null

now=$(<"$PROC")
[[ $now == "$TARGET" ]] || die "$KEY reads '$now' after it was set to $TARGET; the task did not plant."
