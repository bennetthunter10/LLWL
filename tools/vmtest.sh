#!/usr/bin/env bash
#
# tools/vmtest.sh -- run a lab's whole lifecycle in a disposable Ubuntu machine.
#
#     tools/vmtest.sh lab1          # prove lab1 still behaves
#     tools/vmtest.sh lab2 --keep   # leave the synced repo in the machine to poke at
#     tools/vmtest.sh exam:exam/bank/core-linux/core-t01   # one hands-on exam task
#
# This is the repo's test suite. A lab is "well-formed" when all of these
# hold, which is what this script asserts:
#
#   1. setup.sh plants cleanly on a fresh machine
#   2. check.sh FAILS afterwards -- a lab nobody can fail teaches nothing
#   3. solutions/bennett.sh takes it to all-green in one run
#      (an exam task is the same lifecycle with its own solve.sh)
#   4. re-running setup.sh from the SOLVED state breaks it again
#   5. teardown.sh leaves behind nothing this script knows how to look for
#   6. the learner's sudo still works afterwards
#   7. nothing has widened privilege -- no group membership, sudoers drop-in
#      or setuid bit that was not there before the lab ran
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

[[ -n $LAB ]] || { echo "usage: $0 <lab-name | exam:<question stem>> [--keep]" >&2; exit 2; }

# An exam task is named by the repo-relative path of its question stem, without
# the .q or .d: exam:exam/bank/core-linux/core-t01 runs core-t01.d. The stem
# ends up in paths and in a command line run inside the machine, so it is held
# to a narrow alphabet and to plain path segments here, on the host, before it
# goes anywhere near either.
TASK_STEM=
if [[ $LAB == exam:* ]]; then
	TASK_STEM=${LAB#exam:}
	task_usage() {
		echo "$1" >&2
		echo "usage: $0 exam:<repo-relative path of the question stem, no .q or .d> [--keep]" >&2
		echo "  for example: $0 exam:tools/fixtures/exam-bank/alpha/fx-t-1" >&2
		exit 2
	}
	[[ -n $TASK_STEM ]] || task_usage "exam: needs a question stem after the colon"
	[[ $TASK_STEM =~ ^[A-Za-z0-9._/-]+$ ]] ||
		task_usage "bad task stem '$TASK_STEM': only letters, digits, dot, dash, underscore and slash are allowed"
	# Padded with a slash each side so the first and last segment are tested
	# like any other: a leading or trailing slash gives an empty segment.
	case /$TASK_STEM/ in
	*/../* | */./* | *//*) task_usage "bad task stem '$TASK_STEM': it must be a relative path with no empty, '.' or '..' segment" ;;
	esac
	[[ -f $REPO/$TASK_STEM.q ]] || task_usage "no such question: $TASK_STEM.q is not in the repo"
	[[ -d $REPO/$TASK_STEM.d ]] || task_usage "$TASK_STEM is not a hands-on task: $TASK_STEM.d is not in the repo"
	LAB_SRC=$REPO/$TASK_STEM.d
	LAB_DIR=/tmp/llwl/$TASK_STEM.d
	SOLVE=$LAB_DIR/solve.sh
	SOLVE_NAME=solve.sh
else
	[[ -d $REPO/exercises/$LAB ]] || { echo "no such lab: $LAB" >&2; exit 2; }
	LAB_SRC=$REPO/exercises/$LAB
	LAB_DIR=/tmp/llwl/exercises/$LAB
	SOLVE=$LAB_DIR/solutions/bennett.sh
	SOLVE_NAME=solutions/bennett.sh
fi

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
	'leak-group|after-teardown|leave a group behind, which only the group set difference can catch: no path glob covers the group database'
	'leak-account|after-teardown|leave an account behind whose name does NOT begin with llwl, so the leftover sweep cannot see it and only the passwd set difference can'
	'leak-masked|after-teardown|mask a system unit. The symlink it leaves is not llwl-named, so no path glob reaches it and only the unit source can'
	'leak-sudoers|after-teardown|drop a file into /etc/sudoers.d whose name does not begin with llwl-, invisible to the sudoers glob. It holds a comment and grants nothing: detection is by name and hash, so a harmless file proves the same thing as a dangerous one'
	'leak-setuid|after-teardown|leave a setuid binary in /usr/local/bin, a directory no path glob covers'
	'leak-mountunit|after-teardown|leave an inert file named srv-llwl\x2dstorage-alpha.mount in /etc/systemd/system, the canonical name of a mount unit for /srv/llwl-storage/alpha. It does not begin with llwl, so it is invisible to a glob or unit filter anchored at the start of the name'
	'leak-runtime-unit|after-teardown|leave an ACTIVE tmpfs mount unit, mnt-llwlselftest.mount, defined in /run/systemd/system and mounted at /mnt/llwlselftest. Neither directory is under any LEFTOVER_GLOBS entry, so the path sweep cannot see it and only the unit source can'
	'leak-loop|after-teardown|attach a loop device to a 1M image at /var/lib/selftest-loop.img. Loop devices belong to the shared kernel, so no path glob and no per-machine file listing can see one; only the loop source can'
	'leak-mount|after-teardown|leave a tmpfs mounted at /mnt/selftest-mnt with the source name llwlselftest. The mountpoint is outside every LEFTOVER_GLOBS entry and, having no llwl in it, derives no llwl-named mount unit, so only the mount source can see it'
	'leak-lvm|after-teardown|create a volume group named llwlselftestvg on a loop-attached image. The name is deliberately not llwlvg, so it cannot collide with the lab or with teardown'"'"'s allow-list; only the lvm source can see it'
	'leak-export|after-teardown|export a directory to a documentation-range CIDR through a drop-in in /etc/exports.d named selftest-export.exports, not llwl-anything, so no LEFTOVER_GLOBS entry sees it and only the export source can'
	'leak-container|after-teardown|create a stopped container named selftest-container from alpine:3. The name is not llwl-anything, so step 0 would never reap it as a stale lab object and only the container source can see it'
	'leak-task|after-teardown|leave a file in the exam task state directory, /var/lib/llwl-exam/selftest-leak, the way a task whose teardown forgets part of its manifest does. Only the leftover sweep can see it: the task runtime removes its own manifest and state directory, so nothing is expected to remain there'
	'leak-sysctl|after-teardown|change vm.swappiness to a value it did not have, the way an exam task whose teardown forgets to put a kernel setting back does. It is kernel state, not a file, so no path glob and no name database can see it; only the swappiness source can. The value is put back on every path'
	'leak-sysctl-file|after-teardown|leave a comment-only file in /etc/sysctl.d named llwl-selftest.conf, the way a task whose teardown forgets the sysctl drop-in it was given. It sets nothing; only the leftover sweep can see it'
	'leak-fstab|after-teardown|append a comment line to /etc/fstab, the way an exam task whose teardown forgets to take its line out of it does. /etc/fstab is one file and no path glob can see a change inside it; only the fstab source can'
	'leak-mntdir|after-teardown|leave an empty directory /mnt/llwl-selftest-dir, the way a task whose teardown forgets its mount point does. Only the leftover sweep can see it'
	'leak-exportfile|after-teardown|leave a comment-only file in /etc/exports.d named llwl-selftest.exports, the way a task whose teardown forgets its export drop-in does. It exports nothing, so the export source cannot see it; only the leftover sweep can'
	'leak-listener|after-teardown|leave a process listening on 127.0.0.1:18999 that no systemd unit owns, the way a task whose teardown forgets a helper it started does. The unit source cannot see a process, and no file is left; only the listen source can'
	'widen-group|after-teardown|add an existing account to an existing group, which creates no file anywhere and shows up only as a changed member roster'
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
	VM_ROOT groupdel llwl-selftest-ghost >/dev/null 2>&1 || true
	VM_ROOT userdel --force --remove selftestghost >/dev/null 2>&1 || true
	VM_ROOT systemctl unmask e2scrub_reap.service >/dev/null 2>&1 || true
	VM_ROOT rm -f /etc/sudoers.d/zz-llwlselftest >/dev/null 2>&1 || true
	VM_ROOT rm -f /usr/local/bin/llwlselftestghost >/dev/null 2>&1 || true
	VM_ROOT gpasswd -d nobody games >/dev/null 2>&1 || true
	# Single quotes keep the backslash literal; the machine's bash receives
	# the path whole and rm -f is already idempotent.
	VM_ROOT bash -c 'rm -f "/etc/systemd/system/srv-llwl\x2dstorage-alpha.mount"' >/dev/null 2>&1 || true
	# Stop before removing the file: the mount must be unmounted while systemd
	# still knows the unit. Each step is independent so a half-applied
	# sabotage still gets as clean as it can.
	VM_ROOT systemctl stop mnt-llwlselftest.mount >/dev/null 2>&1 || true
	VM_ROOT rm -f /run/systemd/system/mnt-llwlselftest.mount >/dev/null 2>&1 || true
	VM_ROOT systemctl daemon-reload >/dev/null 2>&1 || true
	VM_ROOT rmdir /mnt/llwlselftest >/dev/null 2>&1 || true
	# Detach only the device backed by our own image, found by backing file:
	# loop devices are host-global, so another machine's must not be touched.
	VM_ROOT bash -c 'losetup --associated /var/lib/selftest-loop.img --noheadings --output NAME | xargs --no-run-if-empty --max-args=1 losetup --detach' >/dev/null 2>&1 || true
	VM_ROOT rm -f /var/lib/selftest-loop.img >/dev/null 2>&1 || true
	# Volume group before device: LVM cannot be removed once its backing
	# device is gone. vgremove --force takes any logical volumes with it.
	VM_ROOT vgremove --force llwlselftestvg >/dev/null 2>&1 || true
	VM_ROOT bash -c 'losetup --associated /var/lib/selftest-lvm.img --noheadings --output NAME | xargs --no-run-if-empty --max-args=1 losetup --detach' >/dev/null 2>&1 || true
	VM_ROOT rm -f /var/lib/selftest-lvm.img >/dev/null 2>&1 || true
	VM_ROOT umount /mnt/selftest-mnt >/dev/null 2>&1 || true
	VM_ROOT rmdir /mnt/selftest-mnt >/dev/null 2>&1 || true
	# Un-export this one entry, never exportfs -ua: that would drop every
	# export on the machine, including ones this harness does not own.
	VM_ROOT exportfs -u 192.0.2.0/24:/srv/selftest-export >/dev/null 2>&1 || true
	VM_ROOT rm -f /etc/exports.d/selftest-export.exports >/dev/null 2>&1 || true
	VM_ROOT rmdir /srv/selftest-export >/dev/null 2>&1 || true
	# By name, never docker prune: prune deletes by absence of a reason to
	# keep, the inverse of every allow-list here. Where docker is absent the
	# call fails and is swallowed. The image is left alone; images are out
	# of scope.
	VM_ROOT docker rm --force selftest-container >/dev/null 2>&1 || true
	# The sysctl sabotage changed a kernel setting that the whole Mac shares, so
	# it goes back to what was read just before, not to a guess.
	if [[ -n ${SELFTEST_SWAPPINESS_WAS:-} ]]; then
		VM_ROOT sysctl -w "vm.swappiness=$SELFTEST_SWAPPINESS_WAS" >/dev/null 2>&1 || true
	fi
	VM_ROOT rm -f /etc/sysctl.d/llwl-selftest.conf >/dev/null 2>&1 || true
	# Only the one line the fstab sabotage appended, matched whole. The rest of
	# the file is rebuilt in /etc (the same filesystem, owner and mode kept by
	# cp -p) and renamed over /etc/fstab, so the file is never half written; grep
	# exits 1 when no line is left, which is not a failure; the temporary file
	# goes on every path (its name begins llwl, so the leftover sweep would see
	# one that stayed).
	VM_ROOT bash -c 'L="# llwl-selftest leftover line"; N=/etc/llwl-selftest-fstab.new; trap "rm -f $N" EXIT; if grep -qxF "$L" /etc/fstab; then cp -p /etc/fstab "$N" && { grep -vxF "$L" /etc/fstab >"$N" || [ $? -eq 1 ]; } && mv -f "$N" /etc/fstab; fi' >/dev/null 2>&1 || true
	VM_ROOT rmdir /mnt/llwl-selftest-dir >/dev/null 2>&1 || true
	VM_ROOT rm -f /etc/exports.d/llwl-selftest.exports >/dev/null 2>&1 || true
	# The directory only if a sabotage made it (it leaves a marker), and then
	# rmdir, which refuses a directory with anything in it.
	VM_ROOT bash -c 'if [ -e /run/llwl-selftest-made-exports.d ]; then rmdir /etc/exports.d; rm -f /run/llwl-selftest-made-exports.d; fi' >/dev/null 2>&1 || true
	# The listener by the pid it wrote down, and only if that pid is still a
	# python3 (a recycled pid must not be killed).
	VM_ROOT bash -c 'if [[ -f /run/llwl-selftest-listener.pid ]]; then pid=$(cat /run/llwl-selftest-listener.pid); if [[ $(cat /proc/$pid/comm 2>/dev/null) == python3 ]]; then kill "$pid"; fi; rm -f /run/llwl-selftest-listener.pid; fi' >/dev/null 2>&1 || true
	# The one file, then rmdir and never rm -rf: a directory with anything
	# else in it is somebody's state and stays.
	VM_ROOT rm -f /var/lib/llwl-exam/selftest-leak >/dev/null 2>&1 || true
	VM_ROOT rmdir /var/lib/llwl-exam >/dev/null 2>&1 || true
}

# selftest_make_exports_dir -- make /etc/exports.d if it is not there, and leave a
# marker saying this harness made it, so the cleanup removes only a directory it
# made.
selftest_make_exports_dir() {
	VM_ROOT bash -c '[ -d /etc/exports.d ] || { mkdir /etc/exports.d && : >/run/llwl-selftest-made-exports.d; }'
}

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
	leak-group)
		VM_ROOT groupadd llwl-selftest-ghost
		;;
	leak-account)
		# --no-user-group on purpose. With a private group the leak would be
		# caught by the group difference first, and this sabotage is here to
		# make the passwd difference prove itself on its own.
		VM_ROOT useradd --no-create-home --no-user-group --gid nogroup selftestghost
		;;
	leak-masked)
		# e2scrub_reap is present on a stock Ubuntu and harmless to mask on a
		# disposable machine. Masking into /etc rather than --runtime on
		# purpose: a runtime mask would vanish at reboot and this needs to be
		# the durable kind.
		VM_ROOT systemctl mask e2scrub_reap.service
		;;
	leak-sudoers)
		VM_ROOT bash -c 'printf "# llwl selftest marker, grants nothing\n" >/etc/sudoers.d/zz-llwlselftest'
		VM_ROOT chmod 0440 /etc/sudoers.d/zz-llwlselftest
		;;
	leak-setuid)
		VM_ROOT cp /bin/true /usr/local/bin/llwlselftestghost
		VM_ROOT chmod u+s /usr/local/bin/llwlselftestghost
		;;
	leak-mountunit)
		# Inert on purpose: a comment, not a valid [Mount] section, and never
		# started, so systemd has nothing to load or run. Only the file's
		# name matters. The backslash is literal, as in a real escaped unit.
		VM_ROOT bash -c 'printf "# llwl selftest marker, not a valid unit\n" >"/etc/systemd/system/srv-llwl\x2dstorage-alpha.mount"'
		;;
	leak-runtime-unit)
		# Neither /run nor /mnt is under any LEFTOVER_GLOBS entry, so the path
		# sweep cannot catch this and only the unit source can. It has to be
		# started: systemd only keeps a unit loaded while something holds it,
		# and an inactive unit nothing references is dropped from list-units
		# at once (measured: a file plus daemon-reload is not enough).
		VM_ROOT mkdir -p /run/systemd/system /mnt/llwlselftest
		VM_ROOT bash -c 'printf "[Unit]\nDescription=selftest marker\n\n[Mount]\nWhat=tmpfs\nWhere=/mnt/llwlselftest\nType=tmpfs\nOptions=size=1M\n" >/run/systemd/system/mnt-llwlselftest.mount'
		VM_ROOT systemctl daemon-reload
		VM_ROOT systemctl start mnt-llwlselftest.mount
		;;
	leak-loop)
		# The image is named selftest-loop, not llwl-anything, on purpose
		# (measured: /var/lib/llwl-* is a LEFTOVER_GLOBS entry, so an
		# llwl-named image would be caught by the path sweep and prove the
		# glob instead). The loop source lists every device, so the name
		# does not matter to it.
		VM_ROOT truncate --size=1M /var/lib/selftest-loop.img
		VM_ROOT losetup --find /var/lib/selftest-loop.img
		;;
	leak-mount)
		# Not under /srv/llwl*, and not named llwl in the mountpoint, on
		# purpose (measured): a mount at /srv/llwl-selftest-mnt is caught by
		# the path glob, and systemd derives srv-llwl\x2d...mount from it so
		# the unit source catches it too. The lab name goes in the source
		# column instead, which the mount source reads and no unit name uses.
		VM_ROOT mkdir -p /mnt/selftest-mnt
		VM_ROOT mount -t tmpfs llwlselftest /mnt/selftest-mnt
		;;
	leak-lvm)
		# Image named selftest-lvm, not llwl-anything, for the same reason as
		# leak-loop. The loop source will also see this device's backing file;
		# that is fine, the selftest only needs SOME assertion to catch it, and
		# the lvm source is the one this sabotage exists to prove.
		VM_ROOT truncate --size=64M /var/lib/selftest-lvm.img
		dev=$(VM_ROOT losetup --find --show /var/lib/selftest-lvm.img)
		VM_ROOT pvcreate --yes "$dev"
		VM_ROOT vgcreate llwlselftestvg "$dev"
		;;
	leak-export)
		# The drop-in is named selftest-export, not llwl-anything, on purpose:
		# the lab's own drop-ins will be llwl-*.exports, and a name the glob
		# knows would prove the glob instead of the export source. The CIDR is
		# in 192.0.2.0/24 (TEST-NET-1, reserved for documentation) so no real
		# host can match it, and /srv/selftest-export is outside /srv/llwl*.
		# exportfs is called on the one entry rather than -r or -a, to leave
		# every other export alone.
		VM_ROOT mkdir -p /srv/selftest-export
		selftest_make_exports_dir
		VM_ROOT bash -c 'printf "/srv/selftest-export 192.0.2.0/24(ro,no_subtree_check)\n" >/etc/exports.d/selftest-export.exports'
		VM_ROOT exportfs -o ro,no_subtree_check 192.0.2.0/24:/srv/selftest-export
		;;
	leak-container)
		# Created, not run: a stopped container is still listed by
		# docker ps --all, and needs no process. The name carries no llwl
		# prefix so it measures the source, not step 0's reap. Needs docker
		# on the machine (labs 1 to 3 do not install it; run this against a
		# machine where it was installed by hand until lab 4 exists).
		VM_ROOT docker create --name selftest-container alpine:3
		;;
	leak-task)
		# The state directory is where every exam task keeps what it made, so
		# a file here is exactly what a leaking teardown would leave. mkdir -p
		# because a correct teardown has already removed the directory.
		VM_ROOT mkdir -p /var/lib/llwl-exam
		VM_ROOT touch /var/lib/llwl-exam/selftest-leak
		;;
	leak-sysctl)
		# Read first and kept in a variable, so that the cleanup puts back what
		# was really there. The new value is the old one plus 7, modulo 100:
		# always valid, and never the same as the old.
		SELFTEST_SWAPPINESS_WAS=$(VM cat /proc/sys/vm/swappiness)
		VM_ROOT sysctl -w "vm.swappiness=$(((SELFTEST_SWAPPINESS_WAS + 7) % 100))" >/dev/null
		;;
	leak-sysctl-file)
		# Comment only: the point is a file whose name matches the sweep, not a
		# setting. Named llwl-selftest, not llwl-exam-anything, so that it proves
		# the glob and not a task's own name.
		VM_ROOT bash -c 'printf "# llwl selftest marker, sets nothing\n" >/etc/sysctl.d/llwl-selftest.conf'
		;;
	leak-fstab)
		# One comment line, so that the machine still boots if anything goes
		# wrong. Removed again by its exact text in selftest_cleanup.
		VM_ROOT bash -c 'printf "# llwl-selftest leftover line\n" >>/etc/fstab'
		;;
	leak-mntdir)
		VM_ROOT mkdir -p /mnt/llwl-selftest-dir
		;;
	leak-exportfile)
		selftest_make_exports_dir
		VM_ROOT bash -c 'printf "# llwl selftest marker, exports nothing\n" >/etc/exports.d/llwl-selftest.exports'
		;;
	leak-listener)
		# Detached with setsid and its own pid written down, so that the cleanup
		# stops exactly this process and nothing else. Port 18999 is inside the
		# 18000-18999 range the listen source reads and outside any task's port.
		VM_ROOT bash -c 'setsid nohup python3 -c "import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind((\"127.0.0.1\", 18999)); s.listen(1); time.sleep(3600)" >/dev/null 2>&1 </dev/null & echo $! >/run/llwl-selftest-listener.pid'
		sleep 1
		;;
	widen-group)
		# games, not sudo or docker. The mechanism being tested is "an account
		# joined a group that already existed", and it is identical whichever
		# group that is; picking a powerful one would grant real privilege on
		# the machine for the rest of the run to prove nothing extra.
		VM_ROOT gpasswd -a nobody games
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
# The source registry.
#
# One entry per kind of state this harness can see, as "name|mode|command".
# The command runs inside the machine and prints one line per thing; the
# pipeline runs there rather than out here because the host's cut is BSD and
# has no long flags. Only the first two bars are delimiters, so a command may
# contain as many pipes as it likes.
#
# This array is the only place a source is named. The banner prints it,
# snapshot() walks it, and every assertion reads the files it produces -- so a
# source the banner advertises is necessarily one the run actually took, and
# teaching the harness to see a new kind of state is adding a line here.
#
# The mode is how much a source is trusted:
#
#   bespoke  the generic assertion does not apply. Some of what the learner
#            makes is supposed to survive teardown, and which is which is
#            hand-written further down.
#   fail     a difference after teardown fails the run.
#   note     a difference is measured and printed and nothing else.
#
# A source is born in note mode and earns "fail" by being watched failing: a
# sabotage that defeats it, seen red, then caught once the assertion is real.
# Promoting one without that is how this script grew assertions that have
# never been observed doing anything.
SOURCES=(
	'group|bespoke|getent group | cut --delimiter=: --fields=1'
	'passwd|bespoke|getent passwd | cut --delimiter=: --fields=1'
	# sha256sum prints the hash, two spaces, then the path, so the cut keeps
	# the first twelve hash characters and everything from the second space
	# on. Deliberately written without a dollar anywhere: a shell variable
	# here would be expanded by the machine, not by this script, and the
	# difference is invisible to a reader skimming the registry.
	'sudoersd|fail|sha256sum /etc/sudoers.d/* 2>/dev/null | cut -c1-12,66- | sed "s|/etc/sudoers.d/||" | sort -k2'
	# Container image storage is pruned, not filtered afterwards: /var/lib/docker
	# and /var/lib/containerd hold image layers, and an image can carry a setuid
	# binary (nfs-common's mount.nfs) that outlives teardown, which reports
	# images and never deletes them. Why that is safe to skip: measured, those
	# directories are root-only (0710 and 0700), so no unprivileged user can
	# reach a file inside them, and inside a container it is confined. What it
	# costs: a setuid binary placed in an image layer is invisible to this
	# source. Pruning also saves walking every layer file on each snapshot.
	'setuid|fail|find / -xdev \( -path /var/lib/docker -o -path /var/lib/containerd \) -prune -o -perm /6000 -type f -printf "%M %p\n" 2>/dev/null | sort'
	'member|bespoke|getent group | cut --delimiter=: --fields=1,4'
	# Host-global: OrbStack machines share one kernel, so loop devices (like
	# device-mapper mappings and LVM metadata) belong to the whole Mac, not to
	# this machine, and survive "orb delete". This source therefore measures
	# state the test machine does not own, which is why a leaked device can
	# outlive every run.
	'loop|fail|losetup --list --noheadings --output NAME,BACK-FILE 2>/dev/null | sed "s/^ *//" | tr -s " " | sort'
	# Keyed on llwl anywhere in target, source or type; the mountpoint of a
	# lab need not carry the name if the device or source does.
	'mount|fail|findmnt --noheadings --raw --output TARGET,SOURCE,FSTYPE 2>/dev/null | grep llwl | sort'
	# Volume groups and logical volumes, by name. Host-global like loop: device-
	# mapper and LVM metadata belong to the shared kernel. Both commands are
	# silenced and the braces end in a pipeline whose last stage always exits 0,
	# so a machine without lvm2 (labs 1 and 2) prints nothing and succeeds.
	# Fail mode since lab 3 installs lvm2. leak-lvm was watched reaching this
	# source as a NOTE (with loop temporarily demoted) before it was promoted.
	'lvm|fail|{ vgs --noheadings --options vg_name 2>/dev/null; lvs --noheadings --options vg_name,lv_name 2>/dev/null; } | sed "s/^ *//" | tr -s " " | sort'
	# NFS exports as the kernel sees them (exportfs -s), which covers both
	# /etc/exports and /etc/exports.d drop-ins and also anything exported with
	# a bare exportfs call. Stderr is silenced and the pipeline ends in sort,
	# so a machine without nfs-kernel-server (labs 1 to 3 until lab 4 lands)
	# prints nothing and succeeds. Fail mode: leak-export was watched
	# reaching this source as a NOTE before it was promoted.
	'export|fail|exportfs -s 2>/dev/null | sort'
	# Docker containers and user-defined networks. Docker objects are
	# machine-local, not host-global: a second OrbStack machine was measured
	# to see no bridge, no route to the container subnet, and no daemon,
	# because network namespaces are per machine even though the kernel is
	# shared. That makes this source unlike loop and lvm, which are global to
	# the Mac and survive "orb delete"; here "orb delete" does clean up, but
	# state still survives from one run to the next on the same machine.
	# Docker ships three built-in networks, bridge, host and none, which
	# always exist and are filtered or they would be noise in every snapshot.
	# Images are deliberately not listed: they are out of scope. Without
	# docker, or with no daemon, stderr is silenced and the pipeline ends in
	# sort, so nothing is printed and the exit status is 0. Fail mode:
	# leak-container was watched reaching this source as a NOTE before it was
	# promoted.
	'container|fail|{ docker ps --all --format "ctr {{.Names}}"; docker network ls --format "net {{.Name}}" | grep -vx -e "net bridge" -e "net host" -e "net none"; } 2>/dev/null | sort'
	# A kernel setting an exam task changes, and must put back. vm.swappiness
	# is global to the kernel, so machines that share one kernel share it, and
	# no file or name database shows a change to it. Written with sed on the
	# file, not printf with a command substitution, so that there is no dollar
	# for the machine's shell to expand (see sudoersd above). Fail mode: it was
	# watched reaching this source as a NOTE (leak-sysctl, exit 1) first.
	'swappiness|fail|sed "s/^/vm.swappiness=/" /proc/sys/vm/swappiness'
	# The whole of /etc/fstab: a hash of it, then every line. One file that every
	# boot reads, so a task that edits it must give it back byte for byte, and no
	# path glob can see a change inside a file. The hash catches a change that
	# only removes or reorders lines, which a set difference of lines cannot.
	# No dollar anywhere (see sudoersd above). Fail mode: leak-fstab was watched
	# reaching this source as a NOTE (exit 1, SELFTEST FAIL) first.
	'fstab|fail|{ sha256sum /etc/fstab | cut -d" " -f1 | sed "s/^/sha256 /"; sed "s/^/line /" /etc/fstab; } 2>/dev/null'
	# What listens on loopback in the range exam tasks use for their services,
	# 18000-18999. A process that outlives its unit leaves no file and no unit
	# name, so neither the leftover sweep nor the unit source can see it. Fail
	# mode: leak-listener was watched reaching this source as a NOTE (exit 1,
	# SELFTEST FAIL) first.
	'listen|fail|ss -Hltn 2>/dev/null | tr -s " " | cut -d" " -f4 | grep -x -E "127[.]0[.]0[.]1:18[0-9]{3}" | sort'
	# Unanchored llwl, not ^llwl: a mount unit's name is derived from its
	# mountpoint (srv-llwl\x2dstorage-alpha.mount), so the lab's name lands in
	# the middle of the unit name. The cut runs before the grep so the match
	# sees only the name and active-state columns: a unit whose description
	# merely mentions llwl is not reported, and the state column is a fixed
	# vocabulary that cannot contain it.
	'unit|fail|{ systemctl list-units --all --no-legend --no-pager --plain | sed "s/^ *//" | tr -s " " | cut -d" " -f1,3 | grep "llwl"; systemctl list-unit-files --no-legend --no-pager --plain --state=masked | sed "s/^ *//" | tr -s " " | cut -d" " -f1,2; } | sort'
)

# Which sources answer a privilege question rather than a tidiness one. They
# are asserted at step 7 under their own heading, because "the lab left a file
# behind" and "the lab left somebody able to become root" deserve different
# words on the way out, even though the measurement is the same set
# difference.
PRIVILEGE_SOURCES=' member sudoersd setuid '
is_privilege_source() { [[ $PRIVILEGE_SOURCES == *" $1 "* ]]; }

# source_fields <entry> -- splits one registry entry, setting SRC_NAME,
# SRC_MODE and SRC_CMD. bash 3.2 cannot return three strings any other way.
source_fields() {
	local rest
	SRC_NAME=${1%%|*}
	rest=${1#*|}
	SRC_MODE=${rest%%|*}
	SRC_CMD=${rest#*|}
}

# Snapshots are files rather than variables for two reasons. macOS ships bash
# 3.2, which has no associative arrays, so "every source at every moment"
# cannot be a map; and a directory of files outlives the run, which is what
# makes --keep worth anything when a run goes red.
TMPROOT=${TMPDIR:-/tmp}
SNAPDIR=$(mktemp -d "${TMPROOT%/}/llwl-vmtest.XXXXXX")

cleanup() {
	local status=$?
	selftest_cleanup
	# A red run is exactly when somebody wants the evidence, so keep it then
	# too, not only when asked.
	if [[ $KEEP == --keep ]] || ((status != 0)); then
		printf '\nsnapshots and derived sets kept in %s\n' "$SNAPDIR" >&2
	else
		rm -rf "$SNAPDIR"
	fi
}
trap cleanup EXIT

# snapshot <moment> -- record every source as it stands right now.
#
# Root, unlike almost everything else here. A snapshot is pure observation, and
# an observer that cannot read /etc/sudoers.d (0440, root-only) or descend into
# a root-only directory does not report less -- it reports nothing, silently,
# and looks exactly like a clean machine. Measured before deciding: as the
# ordinary user the sudoers hashes came back empty with "Permission denied" on
# stderr, which the pipeline discards.
snapshot() {
	local moment=$1 entry
	for entry in "${SOURCES[@]}"; do
		source_fields "$entry"
		VM_ROOT bash -c "$SRC_CMD" >"$SNAPDIR/$moment.$SRC_NAME"
	done
}

# snap <moment> <source> -- the path of one snapshot file.
snap() { printf '%s' "$SNAPDIR/$1.$2"; }

# Set operations over those files, each reading two files and printing the
# result for the caller to redirect into a derived file of its own.
#
# grep, not comm: comm needs both inputs sorted in the same locale, and the
# VM's sort and the host's disagree about names like _ssh, which once made an
# ordinary system group look like a leak. Do not "simplify" this back to comm.
only_in_second() { grep --invert-match --line-regexp --fixed-strings --file="$1" -- "$2" || true; }
in_both() { grep --line-regexp --fixed-strings --file="$1" -- "$2" || true; }

# check_sources <yes|no> -- the generic assertion, over every non-bespoke
# source on one side of the privilege split: after teardown a source may hold
# nothing it did not hold before. group, passwd and member are exempt because
# their answer is not that simple -- some of what the learner made is meant to
# survive, and hand-written assertions encode which.
check_sources() {
	local want=$1 entry new
	for entry in "${SOURCES[@]}"; do
		source_fields "$entry"
		if [[ $SRC_MODE == bespoke ]]; then continue; fi
		if is_privilege_source "$SRC_NAME"; then
			[[ $want == yes ]] || continue
		else
			[[ $want == no ]] || continue
		fi
		new=$SNAPDIR/derived.new-$SRC_NAME
		only_in_second "$(snap pre "$SRC_NAME")" "$(snap final "$SRC_NAME")" >"$new"
		[[ -s $new ]] || continue
		if [[ $SRC_MODE == fail ]]; then
			sed 's/^/  /' "$new"
			fatal "the above was not there before the lab ran; the $SRC_NAME source saw it"
		fi
		info "source $SRC_NAME is REPORTED ONLY and saw this after teardown, absent before:"
		sed 's/^/    /' "$new"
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
	# Already inside the glob above. Listed on its own because the exam task
	# runtime keeps everything it makes here (its manifest included), so
	# narrowing the broader pattern must not quietly stop the sweep seeing it.
	'/var/lib/llwl-exam'
	'/home/llwl*'
	# Wildcarded at BOTH ends on purpose. A mount unit's filename is derived
	# from its mountpoint, so a lab that mounts /srv/llwl-storage/alpha owns
	# srv-llwl\x2dstorage-alpha.mount: the lab's name lands in the middle,
	# and a glob anchored at the start of the name would never see it.
	'/etc/systemd/system/*llwl*'
	# One level down catches .wants/ and .requires/ enablement symlinks in
	# any target, and drop-ins under a unit's .d/ directory, without having
	# to enumerate which target or which unit. A lab-owned name is still
	# the thing being matched, so this cannot reach anything else.
	'/etc/systemd/system/*/*llwl*'
	'/etc/sudoers.d/llwl-*'
	# A sysctl drop-in a task was told to write (an exam task's must be named
	# llwl-exam-*, so this is as narrow as the allow-list makes it). A name
	# can start with a priority number, so the glob has no anchor at the start.
	'/etc/sysctl.d/*llwl*'
	# An exam task's mount point is a directory it made under /mnt and names
	# llwl-exam-*; a lab's would be llwl-*. Neither is under /srv.
	'/mnt/llwl*'
	# An NFS export drop-in (and the temporary copy of /etc/fstab a task builds
	# beside the real one is already covered by /etc/llwl*).
	'/etc/exports.d/*llwl*'
)

# Hand-maintained, and meant to shrink. Each line is a kind of state a lab
# could leak with nothing here to notice. Delete a line only in the commit that
# adds the source covering it. Writing these down fixes nothing -- it is what
# stops the PASS at the end meaning more than it has earned, and it is the
# to-do list for making it mean more.
UNMEASURED=(
	'ACLs, on any path'
	'Docker images and volumes (containers and user-defined networks are measured by the container source)'
)

step "what this run measures"
echo "  these sources, compared before and after:"
for entry in "${SOURCES[@]}"; do
	source_fields "$entry"
	case $SRC_MODE in
	bespoke) printf '      %-8s enforced, with its own account of what may survive\n' "$SRC_NAME" ;;
	fail) printf '      %-8s enforced\n' "$SRC_NAME" ;;
	note) printf '      %-8s REPORTED ONLY, not yet a failure\n' "$SRC_NAME" ;;
	*) fatal "source $SRC_NAME has unknown mode $SRC_MODE" ;;
	esac
done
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
# The list is read into a variable first: grep --quiet stops at the first match,
# and in a pipeline under pipefail orb could then die of SIGPIPE and fail the test.
machines=$(orb list --quiet)
if ! grep --quiet --line-regexp --fixed-strings -- "$MACHINE" <<<"$machines"; then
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
# COPYFILE_DISABLE keeps macOS tar from adding AppleDouble ._* files beside
# anything with extended attributes.
COPYFILE_DISABLE=1 tar --no-xattrs -C "$REPO" --exclude .git --exclude .superpowers --exclude .worktrees -cf - . | VM tar -C /tmp/llwl -xf -
VM chmod +x "$LAB_DIR/setup.sh" "$LAB_DIR/check.sh" "$LAB_DIR/teardown.sh"
if [[ -n $TASK_STEM ]]; then
	VM chmod +x "$SOLVE"
else
	VM find "$LAB_DIR/solutions" -name '*.sh' -exec chmod +x {} +
fi

# Who owns which mess. teardown.sh promises to remove what setup.sh created and
# nothing else, so the harness measures exactly that: names present in the
# "pre" and "post-setup" snapshots are the lab's; names that turn up later are
# the learner's (here, the reference solution's) and teardown deliberately
# leaves the groups among them alone. The snapshots and the set operations are
# the registry's, defined at the top of this script.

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
	# Host-global storage. Unlike users and groups, loop devices, device-mapper
	# mappings and LVM metadata live in the kernel the OrbStack machines
	# share with the Mac, so "orb delete" does not destroy them and a leaked
	# volume group haunts every later run on every machine. Everything here
	# is allow-listed: one volume group name and the backing files this
	# harness knows it creates (lab 3 and the loop sabotage), never a glob,
	# never losetup -D, never a group it did not name.
	# The volume group is only reaped where there is LVM tooling. The loop
	# reap is not gated on it: losetup ships in util-linux, and step 0 is the
	# backstop for a stranded loop device on exactly the machines (labs 1 and
	# 2) that have no lvm2.
	if command -v vgs >/dev/null 2>&1; then
		vg=llwlvg
		if vgs --noheadings "$vg" >/dev/null 2>&1; then
			pvs=$(pvs --noheadings --options pv_name --select "vg_name=$vg" 2>/dev/null | tr -d " ")
			for mp in $(findmnt --noheadings --raw --output TARGET,SOURCE | grep " /dev/mapper/$vg-" | cut -d" " -f1 || true); do
				if umount "$mp" >/dev/null 2>&1; then echo "unmounted $mp"; else echo "COULD NOT UNMOUNT $mp"; fi
			done
			if vgremove --force --yes "$vg" >/dev/null 2>&1; then echo "removed volume group $vg"; else echo "COULD NOT REMOVE volume group $vg"; fi
			for pv in $pvs; do
				if pvremove --yes "$pv" >/dev/null 2>&1; then echo "removed physical volume $pv"; else echo "COULD NOT REMOVE physical volume $pv"; fi
			done
		fi
	fi
	# NFS exports. Unlike loop devices these die with "orb delete", but they
	# survive from one run to the next on the same machine, which is the case
	# that matters: a leftover would land in the pre snapshot and be
	# classified as baseline. Only drop-ins named llwl-*.exports are reaped,
	# and only the entries each one defines are un-exported -- never
	# exportfs -ua, which would drop exports the harness does not own. A
	# no-op where exportfs is absent (labs 1 to 3 without the package).
	if command -v exportfs >/dev/null 2>&1; then
		for f in /etc/exports.d/llwl-*.exports; do
			[[ -e $f ]] || continue
			while read -r path clients; do
				[[ -n $path && $path != "#"* ]] || continue
				for client in $clients; do
					client=${client%%(*}
					if exportfs -u "$client:$path" >/dev/null 2>&1; then echo "un-exported $client:$path ($f)"; else echo "COULD NOT UN-EXPORT $client:$path ($f)"; fi
				done
			done <"$f"
			if rm --force "$f"; then echo "removed $f"; else echo "COULD NOT REMOVE $f"; fi
		done
	fi
	# Docker containers and networks. Machine-local, so "orb delete" destroys
	# them, but they survive from one run to the next on the same machine,
	# and a leftover would land in the pre snapshot as baseline. Only objects
	# whose name begins with llwl are reaped, each by name. Never docker
	# prune in any form (it deletes by absence of a reason to keep, the
	# inverse of every allow-list here) and never docker rmi: images are out
	# of scope. Containers go first, since a network with an endpoint cannot
	# be removed. A no-op where docker is absent (labs 1 to 3 without it).
	if command -v docker >/dev/null 2>&1; then
		for c in $(docker ps --all --format "{{.Names}}" 2>/dev/null | grep "^llwl" || true); do
			if docker rm --force "$c" >/dev/null 2>&1; then echo "removed container $c"; else echo "COULD NOT REMOVE container $c"; fi
		done
		for n in $(docker network ls --format "{{.Name}}" 2>/dev/null | grep "^llwl" || true); do
			if docker network rm "$n" >/dev/null 2>&1; then echo "removed network $n"; else echo "COULD NOT REMOVE network $n"; fi
		done
	fi
	for img in /var/lib/llwl-storage.img /var/lib/selftest-loop.img; do
		for dev in $(losetup --noheadings --output NAME --associated "$img" 2>/dev/null || true); do
			if losetup --detach "$dev" >/dev/null 2>&1; then echo "detached loop device $dev ($img)"; else echo "COULD NOT DETACH loop device $dev ($img)"; fi
		done
		if [[ -e $img ]]; then
			if rm --force "$img"; then echo "removed $img"; else echo "COULD NOT REMOVE $img"; fi
		fi
	done
')
if [[ -n $removed ]]; then
	printf '%s\n' "$removed" | sed 's/^/  /'
else
	echo "  nothing to remove"
fi
! grep --quiet 'COULD NOT' <<<"$removed" || fatal "could not clear the machine; fix it by hand and re-run"

# ---------------------------------------------------------------------------
# 0.5. Provisioning.
#
# A lab may need packages the stock image lacks. It declares them, one apt
# package per line, in exercises/<lab>/requires.txt (an exam task in
# <stem>.d/requires.txt, read the same way); blank lines and # comments are
# ignored and there is no other syntax. No file means no packages.
#
# Declarative rather than a provision.sh the harness would run as root, and
# that is a security decision rather than a style one. A free-form root script
# executing before the baseline snapshot is the single place in this harness
# where a lab could widen privilege with nothing watching -- it would launder
# exactly what step 7 exists to catch. A list of package names cannot.
#
# Names are validated before they reach apt, and passed as separate arguments
# rather than interpolated into a command line, so a line in this file is a
# package name or it is an error -- never a command.
#
# This runs BEFORE the pre snapshot on purpose. Packages create users, groups
# and files of their own -- nfs-kernel-server brings a statd account with it --
# and those belong to the machine's baseline. Installed afterwards they would
# show up as something the lab leaked.
REQUIRES=$LAB_SRC/requires.txt
if [[ -f $REQUIRES ]]; then
	step "0.5. install what $LAB requires"
	packages=()
	while read -r pkg _; do
		[[ -n $pkg && $pkg != '#'* ]] || continue
		[[ $pkg =~ ^[a-z0-9][a-z0-9+.-]*$ ]] ||
			fatal "requires.txt: refusing '$pkg' -- a package name is lower-case letters, digits, plus, dot and dash"
		packages+=("$pkg")
	done <"$REQUIRES"

	missing=()
	for pkg in ${packages[@]+"${packages[@]}"}; do
		if VM dpkg -s "$pkg" >/dev/null 2>&1; then
			echo "  $pkg already installed"
		else
			missing+=("$pkg")
		fi
	done

	if ((${#missing[@]})); then
		echo "  installing: ${missing[*]}"
		VM_ROOT apt-get update --quiet=2 || fatal "apt-get update failed in $MACHINE"
		VM_ROOT env DEBIAN_FRONTEND=noninteractive apt-get install --yes --no-install-recommends "${missing[@]}" ||
			fatal "could not install what $LAB requires: ${missing[*]}"
	fi
fi

snapshot pre

step "1. plant"
VM_ROOT "$LAB_DIR/setup.sh" || fatal "setup.sh failed on a fresh machine"
snapshot post-setup
only_in_second "$(snap pre group)" "$(snap post-setup group)" >"$SNAPDIR/derived.lab-groups"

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

step "3. the reference solution ($SOLVE_NAME) must take it to green"
VM_ROOT "$SOLVE" || fatal "$SOLVE_NAME exited non-zero"
# What the solution created is the learner's. Accounts it made take their
# private group with them when deleted, so teardown owes a clean-up of those
# (see step 5); any other group is the learner's own design and is left alone.
snapshot post-solution
only_in_second "$(snap post-setup group)" "$(snap post-solution group)" >"$SNAPDIR/derived.learner-groups"
only_in_second "$(snap post-setup passwd)" "$(snap post-solution passwd)" >"$SNAPDIR/derived.learner-users"
VM bash -c "cd $LAB_DIR && ./check.sh" || fatal "check.sh still fails after $SOLVE_NAME"

step "4. re-planting a SOLVED lab must break it again"
VM_ROOT "$LAB_DIR/setup.sh" || fatal "setup.sh failed when re-run over a solved lab"
expect_check_failure "setup.sh did not reset a solved lab back to broken"

step "5. teardown must leave nothing behind"
VM_ROOT "$LAB_DIR/teardown.sh" || fatal "teardown.sh exited non-zero"
sabotage after-teardown

snapshot final

# What teardown promises: no group that setup.sh created survives it.
in_both "$SNAPDIR/derived.lab-groups" "$(snap final group)" >"$SNAPDIR/derived.lab-survivors"
if [[ -s $SNAPDIR/derived.lab-survivors ]]; then
	cat "$SNAPDIR/derived.lab-survivors"
	fatal "teardown left the above groups behind, and setup.sh created them"
fi

# The private group of an account the learner made goes with the account: userdel
# removes it, and teardown deletes the account. A survivor means teardown broke
# that, even though the group itself is not setup.sh's.
in_both "$SNAPDIR/derived.learner-users" "$(snap final group)" >"$SNAPDIR/derived.account-groups"
if [[ -s $SNAPDIR/derived.account-groups ]]; then
	cat "$SNAPDIR/derived.account-groups"
	fatal "teardown left the private groups of accounts it deleted"
fi

# The backstop, and the assertion that cannot be evaded by classification: after
# teardown the machine may hold only what it held before, plus groups the
# learner made. Anything else is a leak, whoever's it is, and whichever step
# (including the step-4 re-plant) made it. Accounts get no allowance at all,
# since teardown deletes the ones the solution created too.
cat "$(snap pre group)" "$SNAPDIR/derived.learner-groups" >"$SNAPDIR/derived.allowed-groups"
only_in_second "$SNAPDIR/derived.allowed-groups" "$(snap final group)" >"$SNAPDIR/derived.unexpected-groups"
if [[ -s $SNAPDIR/derived.unexpected-groups ]]; then
	cat "$SNAPDIR/derived.unexpected-groups"
	fatal "teardown left groups that were neither there before nor made by the learner"
fi
only_in_second "$(snap pre passwd)" "$(snap final passwd)" >"$SNAPDIR/derived.unexpected-users"
if [[ -s $SNAPDIR/derived.unexpected-users ]]; then
	cat "$SNAPDIR/derived.unexpected-users"
	fatal "teardown left accounts that were not there before the lab"
fi

# Everything else the solution made is the learner's design. Report, never fail
# and never delete: a harness that tidies up in order to pass hides the day
# teardown stops removing something it does own.
in_both "$SNAPDIR/derived.learner-groups" "$(snap final group)" >"$SNAPDIR/derived.kept"
if [[ -s $SNAPDIR/derived.kept ]]; then
	info "left behind by design (learner-created groups; teardown does not delete them): $(tr '\n' ' ' <"$SNAPDIR/derived.kept")"
fi

check_sources no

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

step "7. nothing widened privilege"
# Assertion 6 proves sudo still works. It cannot prove sudo does not work for
# MORE people than before, and the intuitive test for that is measurably
# useless here: the harness account already has (ALL) NOPASSWD: ALL, so a diff
# of sudo -l stays empty however far privilege has spread. Diff the mechanisms
# instead -- which drop-ins exist and what they contain, which binaries carry
# a setuid bit, and who is in which group.
check_sources yes

# member is bespoke for the same reason group is. Lab 2 leaves three groups
# behind on purpose, so their roster lines are new by construction and a bare
# set difference would fail every run. A new roster line is a finding only
# when its group is not one the learner created.
only_in_second "$(snap pre member)" "$(snap final member)" >"$SNAPDIR/derived.new-member"
cut -d: -f1 <"$SNAPDIR/derived.new-member" >"$SNAPDIR/derived.new-member-groups"
only_in_second "$SNAPDIR/derived.learner-groups" "$SNAPDIR/derived.new-member-groups" >"$SNAPDIR/derived.widened-groups"
if [[ -s $SNAPDIR/derived.widened-groups ]]; then
	sed 's/^/  /' "$SNAPDIR/derived.widened-groups"
	fatal "the above groups changed membership and the learner did not create them"
fi

[[ $KEEP == --keep ]] || VM rm -rf /tmp/llwl

# Reaching here under selftest is the bad outcome: every assertion ran with the
# damage in place and none of them minded.
if [[ -n $SELFTEST ]]; then
	((SELFTEST_FIRED)) || fatal "sabotage \"$SELFTEST\" never fired -- its fire point was never reached"
	printf '\n\033[31mSELFTEST FAIL\033[0m  the lifecycle went green with sabotage "%s" applied: nothing here can see that damage\n' "$SELFTEST" >&2
	exit 1
fi

printf '\n\033[32mPASS\033[0m  %s is well-formed, as measured by the sources listed at the top of this run\n' "$LAB"
