#!/usr/bin/env bash
#
# tools/vmtest.sh -- run a lab's whole lifecycle in a disposable Ubuntu machine.
#
#     tools/vmtest.sh lab1          # prove lab1 still behaves
#     tools/vmtest.sh lab2 --keep   # leave the synced repo in the machine to poke at
#
# This is the repo's test suite. A lab is "well-formed" when all of these
# hold, which is what this script asserts:
#
#   1. setup.sh plants cleanly on a fresh machine
#   2. check.sh FAILS afterwards -- a lab nobody can fail teaches nothing
#   3. solutions/bennett.sh takes it to all-green in one run
#   4. re-running setup.sh from the SOLVED state breaks it again
#   5. teardown.sh leaves behind nothing this script knows how to look for
#   6. the learner's sudo still works afterwards
#
# Assertion 5 is narrower than it sounds, and the narrowness is the point. The
# verdict is a set difference over a pair of name databases plus a sweep of a
# fixed list of path globs -- which every run prints before it does anything. A
# lab can leak anything not on that list and still be called well-formed. The
# list grows as labs start using kinds of state it does not cover; until then,
# the banner says out loud what a PASS is worth.
#
# Development happens on macOS, so none of this can run on the host.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
REPO=$(cd -- "$HERE/.." && pwd)
MACHINE=${LLWL_TEST_MACHINE:-llwl-test}
LAB=${1:-}
KEEP=${2:-}
SELFTEST=${LLWL_SELFTEST:-}
SELFTEST_FIRED=0

[[ -n $LAB ]] || { echo "usage: $0 <lab-name> [--keep]" >&2; exit 2; }
[[ -d $REPO/exercises/$LAB ]] || { echo "no such lab: $LAB" >&2; exit 2; }

# Everything that runs inside the machine goes through here, so swapping
# OrbStack for lima or multipass means changing these two functions only.
#
# There is deliberately no "--" between the orb flags and the command: `orb run`
# rejects it as an unknown flag, and it stops parsing flags at the command anyway.
VM() { orb -m "$MACHINE" "$@"; }

# Root-requiring scripts are run as the machine's ordinary user and escalated
# with sudo, exactly as a learner does -- NOT with `orb -u root`. Run directly
# as root, SUDO_USER is unset, and labs read it to learn which human account to
# act on (lab1's solution adds $SUDO_USER to llwlops). The lab would then be
# unsolvable under test although it works fine for a real learner. Do not
# "simplify" this into `-u root`.
VM_ROOT() { orb -m "$MACHINE" sudo -- "$@"; }

info() { printf '\033[33mNOTE\033[0m  %s\n' "$1"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

# fatal() means something different in selftest mode, where a FAIL is the
# result we are hoping for. See the selftest section immediately below; the
# ordinary case is the last two lines.
fatal() {
	printf '\033[31mFAIL\033[0m  %s\n' "$1" >&2
	if [[ -n $SELFTEST ]]; then
		if ((SELFTEST_FIRED)); then
			printf '\n\033[32mSELFTEST PASS\033[0m  the harness noticed sabotage "%s" -- the FAIL above is the point\n' "$SELFTEST"
			exit 0
		fi
		# The run died before the damage was done, so it failed for some
		# unrelated reason and tells us nothing about what the harness can
		# see. Exit 2, not 1: "inconclusive" must not read as "not caught".
		printf '\n\033[31mSELFTEST INCONCLUSIVE\033[0m  died before sabotage "%s" was applied\n' "$SELFTEST" >&2
		exit 2
	fi
	exit 1
}

# ---------------------------------------------------------------------------
# Testing the test.
#
# An assertion nobody has watched fail is an assertion nobody has tested. Most
# of this script's assertions have only ever been seen green, which is exactly
# the state in which a test quietly stops testing -- a glob that matches
# nothing, a comparison against an empty string. So the script can damage the
# machine on purpose, at a named point, and the run then passes ONLY if the
# damage is noticed:
#
#     LLWL_SELFTEST=leak-unit tools/vmtest.sh lab2
#
# Exit 0 means the harness caught it; exit 1 means the whole lifecycle went
# green with the damage in place, and whatever assertion should have caught it
# is blind. Exit 2 means the run broke before the sabotage was applied.
#
# Format: name|fire point|what it does.
SELFTEST_CATALOGUE=(
	'leak-unit|after-teardown|leave a dangling enablement symlink in /etc/systemd/system/multi-user.target.wants/, the way a teardown that removes a unit file but forgets to run systemctl disable does'
)

selftest_usage() {
	echo "known sabotages:" >&2
	local entry name fire desc
	for entry in "${SELFTEST_CATALOGUE[@]}"; do
		IFS='|' read -r name fire desc <<<"$entry"
		printf '  %-12s fires %-16s %s\n' "$name" "$fire" "$desc" >&2
	done
}

if [[ -n $SELFTEST ]]; then
	# A typo must not silently turn selftesting off and hand back a green run.
	known=0
	for entry in "${SELFTEST_CATALOGUE[@]}"; do
		if [[ ${entry%%|*} == "$SELFTEST" ]]; then known=1; fi
	done
	if ((!known)); then
		echo "unknown LLWL_SELFTEST sabotage: $SELFTEST" >&2
		selftest_usage
		exit 2
	fi
fi

# Sabotage damages a machine that other runs will reuse, so it is always undone
# -- including on the FAIL path, which is the path a successful selftest takes.
selftest_cleanup() {
	[[ -n $SELFTEST ]] || return 0
	VM_ROOT rm -f /etc/systemd/system/multi-user.target.wants/llwl-selftest-ghost.service >/dev/null 2>&1 || true
}
trap selftest_cleanup EXIT

fire_sabotage() {
	case $1 in
	leak-unit)
		# Dangling on purpose: the unit file is gone, as teardown intends,
		# and only the enablement symlink survives. systemd reports this as
		# a broken symlink at the next daemon-reload.
		VM_ROOT mkdir -p /etc/systemd/system/multi-user.target.wants
		VM_ROOT ln -sf /etc/systemd/system/llwl-selftest-ghost.service \
			/etc/systemd/system/multi-user.target.wants/llwl-selftest-ghost.service
		;;
	*) fatal "sabotage $1 is in the catalogue but has no implementation" ;;
	esac
}

# Called at each named fire point. A no-op unless that is where the selected
# sabotage wants to happen.
sabotage() {
	[[ -n $SELFTEST ]] || return 0
	local entry name fire desc
	for entry in "${SELFTEST_CATALOGUE[@]}"; do
		IFS='|' read -r name fire desc <<<"$entry"
		[[ $name == "$SELFTEST" && $fire == "$1" ]] || continue
		step "SELFTEST: applying sabotage $name"
		info "$desc"
		fire_sabotage "$name"
		SELFTEST_FIRED=1
	done
}

# ---------------------------------------------------------------------------
# What "leaves nothing behind" is actually measured over.
#
# The step-5 verdict is a set difference over a pair of name databases plus a
# sweep of these globs, and nothing else. Keeping the globs in one array means
# the banner below and the sweep that enforces them cannot drift apart: a path
# shape absent from this array is invisible to this script, and a run says so
# before it starts rather than after it has printed PASS.
LEFTOVER_GLOBS=(
	'/srv/llwl*'
	'/etc/llwl*'
	'/var/log/llwl*'
	'/var/lib/llwl-*'
	'/home/llwl*'
	'/etc/systemd/system/llwl-*'
	# One level down catches .wants/ and .requires/ enablement symlinks in
	# any target, and drop-ins under a unit's .d/ directory, without having
	# to enumerate which target or which unit. A lab-owned name is still
	# the thing being matched, so this cannot reach anything else.
	'/etc/systemd/system/*/llwl-*'
	'/etc/sudoers.d/llwl-*'
)

# Hand-maintained, and meant to shrink. Each line is a kind of state a lab
# could leak with nothing here to notice. Delete a line only in the commit that
# adds the source covering it. Writing these down fixes nothing -- it is what
# stops the PASS at the end meaning more than it has earned, and it is the
# to-do list for making it mean more.
UNMEASURED=(
	'unit state: a lab-planted unit left running, failed or masked'
	'group membership granted to accounts that already existed'
	'what a sudoers drop-in grants: only the presence of /etc/sudoers.d/llwl-* is seen, never its contents'
	'setuid and setgid bits, anywhere'
	'ACLs, on any path'
	'Docker containers, images, networks and volumes'
	'NFS exports, and anything mounted'
)

step "what this run measures"
# "group" and "passwd" are two literals here, not a list the code below reads:
# db_names is still called with a literal argument at each snapshot. Making
# this the single source of truth is the next harness change; until then these
# two names are kept in step with those calls by hand.
echo "  name databases, compared before and after:  group  passwd"
echo "  accounts whose name begins with llwl"
echo "  paths that must not exist once teardown has run:"
printf '      %s\n' "${LEFTOVER_GLOBS[@]}"
echo
echo "  NOT measured -- a lab can leak any of this and still be called well-formed:"
printf '      %s\n' "${UNMEASURED[@]}"

if [[ -n $SELFTEST ]]; then
	echo
	info "SELFTEST MODE: sabotage \"$SELFTEST\" will be applied during this run."
	info "This run passes only if the harness NOTICES it. A green lifecycle is a failure."
fi

# Create the machine on first use. A real VM is required (not a container)
# because the labs need systemd as PID 1.
if ! orb list --quiet | grep --quiet --line-regexp --fixed-strings -- "$MACHINE"; then
	step "create $MACHINE"
	orb create ubuntu:24.04 "$MACHINE"
fi
[[ $(VM ps -p 1 -o comm=) == systemd ]] || fatal "PID 1 in $MACHINE is not systemd; the labs cannot run"

# The learner is not root, so the test account must not be either. OrbStack's
# default user has passwordless sudo, which matches a normal Ubuntu desktop.
#
# .git is dead weight; .superpowers and .worktrees are scratch directories that
# live inside the repo root and must not be shipped (or recursed into).
step "sync the repo into $MACHINE"
VM rm -rf /tmp/llwl
VM mkdir -p /tmp/llwl
tar --no-xattrs -C "$REPO" --exclude .git --exclude .superpowers --exclude .worktrees -cf - . | VM tar -C /tmp/llwl -xf -
VM chmod +x "/tmp/llwl/exercises/$LAB/setup.sh" \
	"/tmp/llwl/exercises/$LAB/check.sh" \
	"/tmp/llwl/exercises/$LAB/teardown.sh"
VM find "/tmp/llwl/exercises/$LAB/solutions" -name '*.sh' -exec chmod +x {} +

LAB_DIR=/tmp/llwl/exercises/$LAB

# Who owns which mess. teardown.sh promises to remove what setup.sh created and
# nothing else, so the harness measures exactly that: names present before and
# after setup.sh are the lab's; names that turn up later are the learner's (here,
# the reference solution's) and teardown deliberately leaves the groups among
# them alone. The pipelines run inside the machine because the host's cut is
# BSD and has no long flags.
#
# The set operations use grep, not comm: comm needs both inputs sorted in the
# same locale, and the VM's sort and the host's disagree about names like _ssh,
# which made an ordinary system group look like a leak. Do not "simplify" this
# back to comm.
db_names() { VM bash -c "getent $1 | cut --delimiter=: --fields=1"; }
only_in_second() { grep --invert-match --line-regexp --fixed-strings --file=<(printf '%s\n' "$1") <<<"$2" || true; }
in_both() { grep --line-regexp --fixed-strings --file=<(printf '%s\n' "$1") <<<"$2" || true; }

# A "nothing leaked" verdict is only worth something if the machine started with
# nothing to leak: anything llwl* that is already here would sit in the "before"
# snapshot, be classified as nobody's, and vanish from every assertion below.
# So establish that baseline rather than hope for it. This is start-of-run setup,
# and it hides nothing: a run that leaks still fails at the end of THAT run.
# (Cleaning after teardown would be different -- it would suppress the assertion.)
#
# Lab 2 leaves the learner's own groups behind by design, so a second run always
# starts with some. Every removal is printed. Everything here goes through
# orb -m "$MACHINE" (VM_ROOT), so it can only ever touch the disposable machine.
step "0. clear llwl* leftovers from earlier runs"
# The script below is single-quoted on purpose: $u and $g must expand inside the
# machine, in the loops that define them, not here on the host where they are unset.
# shellcheck disable=SC2016
removed=$(VM_ROOT bash -c '
	for u in $(getent passwd | cut --delimiter=: --fields=1 | grep "^llwl" || true); do
		loginctl terminate-user "$u" 2>/dev/null || true
		if userdel --force --remove "$u" >/dev/null 2>&1; then echo "removed user $u"; else echo "COULD NOT REMOVE user $u"; fi
	done
	for g in $(getent group | cut --delimiter=: --fields=1 | grep "^llwl" || true); do
		if groupdel "$g" >/dev/null 2>&1; then echo "removed group $g"; else echo "COULD NOT REMOVE group $g"; fi
	done
')
if [[ -n $removed ]]; then
	printf '%s\n' "$removed" | sed 's/^/  /'
else
	echo "  nothing to remove"
fi
! grep --quiet 'COULD NOT' <<<"$removed" || fatal "could not clear the machine; fix it by hand and re-run"

groups_pre=$(db_names group)
users_pre=$(db_names passwd)

step "1. plant"
VM_ROOT "$LAB_DIR/setup.sh" || fatal "setup.sh failed on a fresh machine"
groups_post_setup=$(db_names group)
users_post_setup=$(db_names passwd)
lab_groups=$(only_in_second "$groups_pre" "$groups_post_setup")

# A FAIL token at the START of a result line, not the word anywhere in the
# output: a PASS line whose message happens to contain "FAIL" satisfies a
# substring match, and would let a checker that reported no symptom at all
# through the must-fail steps below. check.sh colours the token when it has a
# terminal and not when it is captured like this, so allow for either.
ESC=$'\033'
printed_a_fail() { grep --quiet --extended-regexp "^[[:space:]]*(${ESC}\[[0-9;]*m)?FAIL" <<<"$1"; }

# Run check.sh and require that it failed *by reporting symptoms*. "Non-zero"
# alone is not enough: orb failing, a missing file, a syntax error (exit 2) or a
# crash (126, 127, a signal) are all non-zero too, and would let a broken lab or a
# broken machine pass the "must fail" steps for the wrong reason. The contract is
# exit 1 plus at least one FAIL line printed by the checker.
expect_check_failure() {
	local status=0
	check_output=$(VM bash -c "cd $LAB_DIR && ./check.sh" 2>&1) || status=$?
	printf '%s\n' "$check_output"
	((status != 0)) || fatal "$1"
	((status == 1)) || fatal "check.sh exited $status, not 1 -- it crashed or could not run rather than reporting symptoms"
	printed_a_fail "$check_output" || fatal "check.sh exited 1 but printed no FAIL line -- it is not reporting symptoms"
}

step "2. check must FAIL on a freshly planted lab"
expect_check_failure "check.sh passed on a freshly planted lab -- nothing is actually broken"

step "3. the reference solution must take it to green"
VM_ROOT "$LAB_DIR/solutions/bennett.sh" || fatal "solutions/bennett.sh exited non-zero"
# What the solution created is the learner's. Accounts it made take their
# private group with them when deleted, so teardown owes a clean-up of those
# (see step 5); any other group is the learner's own design and is left alone.
learner_groups=$(only_in_second "$groups_post_setup" "$(db_names group)")
learner_users=$(only_in_second "$users_post_setup" "$(db_names passwd)")
VM bash -c "cd $LAB_DIR && ./check.sh" || fatal "check.sh still fails after bennett.sh"

step "4. re-planting a SOLVED lab must break it again"
VM_ROOT "$LAB_DIR/setup.sh" || fatal "setup.sh failed when re-run over a solved lab"
expect_check_failure "setup.sh did not reset a solved lab back to broken"

step "5. teardown must leave nothing behind"
VM_ROOT "$LAB_DIR/teardown.sh" || fatal "teardown.sh exited non-zero"
sabotage after-teardown

groups_final=$(db_names group)

# What teardown promises: no group that setup.sh created survives it.
lab_survivors=$(in_both "$lab_groups" "$groups_final")
if [[ -n $lab_survivors ]]; then
	printf '%s\n' "$lab_survivors"
	fatal "teardown left the above groups behind, and setup.sh created them"
fi

# The private group of an account the learner made goes with the account: userdel
# removes it, and teardown deletes the account. A survivor means teardown broke
# that, even though the group itself is not setup.sh's.
account_groups=$(in_both "$learner_users" "$groups_final")
if [[ -n $account_groups ]]; then
	printf '%s\n' "$account_groups"
	fatal "teardown left the private groups of accounts it deleted"
fi

# The backstop, and the assertion that cannot be evaded by classification: after
# teardown the machine may hold only what it held before, plus groups the
# learner made. Anything else is a leak, whoever's it is, and whichever step
# (including the step-4 re-plant) made it. Accounts get no allowance at all,
# since teardown deletes the ones the solution created too.
unexpected_groups=$(only_in_second "$(printf '%s\n%s\n' "$groups_pre" "$learner_groups")" "$groups_final")
if [[ -n $unexpected_groups ]]; then
	printf '%s\n' "$unexpected_groups"
	fatal "teardown left groups that were neither there before nor made by the learner"
fi
unexpected_users=$(only_in_second "$users_pre" "$(db_names passwd)")
if [[ -n $unexpected_users ]]; then
	printf '%s\n' "$unexpected_users"
	fatal "teardown left accounts that were not there before the lab"
fi

# Everything else the solution made is the learner's design. Report, never fail
# and never delete: a harness that tidies up in order to pass hides the day
# teardown stops removing something it does own.
kept=$(in_both "$learner_groups" "$groups_final")
if [[ -n $kept ]]; then
	info "left behind by design (learner-created groups; teardown does not delete them): $(tr '\n' ' ' <<<"$kept")"
fi

# The same globs the banner printed, expanded inside the machine rather than
# out here: ${LEFTOVER_GLOBS[*]} joins them into the command string, and the
# machine's own shell is what matches them against its own filesystem.
leftovers=$(VM bash -c "
	getent passwd | grep -E '^llwl' || true
	ls -d ${LEFTOVER_GLOBS[*]} 2>/dev/null || true
")
if [[ -n ${leftovers//[[:space:]]/} ]]; then
	printf '%s\n' "$leftovers"
	fatal "teardown left the above behind"
fi

step "6. the learner's sudo still works"
VM sudo -n true || fatal "sudo is broken on the test machine after this lab ran"

[[ $KEEP == --keep ]] || VM rm -rf /tmp/llwl

# Reaching here under selftest is the bad outcome: every assertion ran with the
# damage in place and none of them minded.
if [[ -n $SELFTEST ]]; then
	((SELFTEST_FIRED)) || fatal "sabotage \"$SELFTEST\" never fired -- its fire point was never reached"
	printf '\n\033[31mSELFTEST FAIL\033[0m  the lifecycle went green with sabotage "%s" applied: nothing here can see that damage\n' "$SELFTEST" >&2
	exit 1
fi

printf '\n\033[32mPASS\033[0m  %s is well-formed, as measured by the sources listed at the top of this run\n' "$LAB"
