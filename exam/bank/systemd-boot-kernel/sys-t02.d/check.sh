#!/usr/bin/env bash
#
# Exam task sys-t02 -- checker. Run as yourself, not with sudo.
#
# Behavioural: the running value is not evidence, because that is what the
# planted state already has. So it knocks the running value away (to 0), has
# the system load its sysctl configuration from disk ("sysctl --system"), and
# reads the value back. Only a setting that is in a file that loader reads gets
# back to 10; a runtime "sysctl -w" does not.
#
# The loader also reads /run/sysctl.d, which is empty after a boot, and follows
# symlinks, so a file in /run or a link into /tmp would pass that test and still
# not survive a reboot. So the value read back is not enough: some file in the
# directories that exist at boot, whose real path is not in /run, /tmp or
# /dev/shm, has to set it to 10 as well. Any file name in /etc/sysctl.d,
# /etc/sysctl.conf and the library directories count.
#
# The key is kernel-global, so the value found on arrival is put back however
# this script ends: normally, on an error, or on Ctrl-C, SIGTERM or SIGHUP. Only
# SIGKILL cannot be caught, and the task's teardown covers that.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"
# shellcheck source=lib.sh
source "$HERE/lib.sh"

KEY=vm.swappiness
PROC=/proc/sys/vm/swappiness
TARGET=10

need_linux
need_cmd sysctl
refuse_root

# Changing a kernel setting needs root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to change a kernel setting and reload the system's settings, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

# Files in /etc/sysctl.d may be mode 0600; the library reads them through this.
SYSCTL_READ_PREFIX=(sudo -n)

arrival=$(<"$PROC")
[[ $arrival =~ ^[0-9]+$ ]] || die "could not read $KEY from $PROC (got '$arrival')"

# restore -- put the arrival value back. Silent, and never fails: it also runs
# when something has already gone wrong.
restore() {
	sudo -n sysctl -w "$KEY=$arrival" >/dev/null 2>&1 || true
}
trap restore EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

section "$KEY after a reload from disk"

if ! sudo -n sysctl -w "$KEY=0" >/dev/null 2>&1; then
	fail "could not change $KEY to test with"
	finish || exit 1
fi

# The exit status is not used: other settings on the machine may fail to apply
# for reasons that have nothing to do with this one. The value read back is the
# answer.
sudo -n sysctl --system >/dev/null 2>&1 || true

after=$(<"$PROC")
if [[ $after != "$TARGET" ]]; then
	fail "after the settings are loaded from disk, $KEY reads $after, not $TARGET: it would not be $TARGET after a reboot"
elif where=$(persistent_setting_for "$TARGET"); then
	pass "after the settings are loaded from disk, $KEY is $TARGET (set in $where, which a reboot keeps)"
else
	fail "$KEY is $TARGET after the settings are loaded, but nothing that is still there after a reboot sets it: it would not survive one"
fi

finish
