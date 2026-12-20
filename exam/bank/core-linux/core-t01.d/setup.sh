#!/usr/bin/env bash
#
# Exam task core-t01 -- setup. Runs as root, through the exam runner.
#
# Plants a shared project directory that does not share: group llwl-exam-team,
# two members, and /srv/llwl-exam-team owned by that group with mode 770 and no
# setgid bit. Everything it makes is written to the manifest before it is made,
# so a setup that dies halfway is still cleaned up by teardown.sh.
#
# Idempotent: from a solved task it puts the defect back (mode 770, setgid off,
# primary groups as they were). It refuses to touch an account, group or
# directory it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

GROUP=llwl-exam-team
USERS=(llwl-exam-u1 llwl-exam-u2)
DIR=/srv/llwl-exam-team

need_linux
need_root
need_cmd groupadd
need_cmd useradd
need_cmd usermod
need_cmd chmod

# claimed KIND VALUE -- did an earlier run of this task record it?
claimed() {
	local m
	m=$(task_manifest_file)
	[[ -f $m ]] && grep --quiet --line-regexp --fixed-strings -- "${EXAM_TASK_ID:-standalone} $1 $2" "$m"
}

# claim KIND VALUE -- write it down, once, before it is created.
claim() {
	claimed "$1" "$2" || task_manifest_add "$1" "$2"
}

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

if getent group "$GROUP" >/dev/null && ! claimed group "$GROUP"; then
	die "a group named $GROUP already exists and this task did not create it. Rename or remove it, then start the task again."
fi
for u in "${USERS[@]}"; do
	if getent passwd "$u" >/dev/null && ! claimed user "$u"; then
		die "an account named $u already exists and this task did not create it. Rename or remove it, then start the task again."
	fi
	# useradd would fail on a clashing private group half way through.
	if getent group "$u" >/dev/null && ! getent passwd "$u" >/dev/null; then
		die "a group named $u already exists. Rename or remove it, then start the task again."
	fi
done
if [[ -e $DIR || -L $DIR ]] && ! claimed path "$DIR"; then
	die "$DIR already exists and this task did not create it. Move it aside, then start the task again."
fi
if [[ -L $DIR ]] || { [[ -e $DIR ]] && [[ ! -d $DIR ]]; }; then
	die "$DIR is not a plain directory. Move it aside, then start the task again."
fi

# ---------------------------------------------------------------------------
# The team and its two members. A member's own group is their primary one, and
# that is what a file they create gets unless the directory says otherwise.
# userdel removes that private group again, unless somebody has moved the account
# to another primary group first, which strands it. So it is recorded as well,
# BEFORE the account: teardown walks the manifest backwards, so the account goes
# first and the group, if userdel has not already taken it, after.
# ---------------------------------------------------------------------------

claim group "$GROUP"
getent group "$GROUP" >/dev/null || groupadd -- "$GROUP"

for u in "${USERS[@]}"; do
	claim group "$u"
	claim user "$u"
	if getent passwd "$u" >/dev/null; then
		# A re-plant: back to a private primary group and the team as the only
		# supplementary one.
		usermod --gid "$u" --groups "$GROUP" -- "$u"
	else
		useradd \
			--user-group \
			--groups "$GROUP" \
			--no-create-home \
			--home-dir /nonexistent \
			--shell /usr/sbin/nologin \
			--comment "LLWL exam task account" \
			-- "$u"
	fi
done

# ---------------------------------------------------------------------------
# The directory: the team's, writable by the team, and nothing more. A numeric
# mode on a directory leaves a setgid bit that is already there, so the bit is
# cleared by name.
# ---------------------------------------------------------------------------

claim path "$DIR"
[[ -d $DIR ]] || mkdir -- "$DIR"
chown "root:$GROUP" -- "$DIR"
chmod g-s,u=rwx,g=rwx,o= -- "$DIR"
