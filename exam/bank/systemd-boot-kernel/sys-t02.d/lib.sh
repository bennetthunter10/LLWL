# shellcheck shell=bash
#
# Helpers for exam task sys-t02. Source this file, don't execute it. Setup,
# teardown and the checker all need the same two answers: which sysctl
# configuration files set vm.swappiness, and whether one of them would still be
# there after a reboot.

# Every directory "sysctl --system" reads, in the order it reads them, and the
# subset that is still there after a reboot. /run is a tmpfs and is empty at
# boot, so a file there never survives one.
SYSCTL_ALL_FILES=(
	/etc/sysctl.conf
	/etc/sysctl.d/*.conf
	/run/sysctl.d/*.conf
	/usr/local/lib/sysctl.d/*.conf
	/usr/lib/sysctl.d/*.conf
	/lib/sysctl.d/*.conf
)
SYSCTL_PERSISTENT_FILES=(
	/etc/sysctl.conf
	/etc/sysctl.d/*.conf
	/usr/local/lib/sysctl.d/*.conf
	/usr/lib/sysctl.d/*.conf
	/lib/sysctl.d/*.conf
)
SYSCTL_ASSIGN_RE='^[[:space:]]*vm[./]swappiness[[:space:]]*=[[:space:]]*([0-9]+)[[:space:]]*$'

# files_setting_key -- every file that sets vm.swappiness, one per line, each
# file once: /etc/sysctl.d/99-sysctl.conf is a symlink to /etc/sysctl.conf on
# Ubuntu, and two names for one file are one finding.
files_setting_key() {
	local f real seen=$'\n'
	for f in "${SYSCTL_ALL_FILES[@]}"; do
		[[ -f $f ]] || continue
		grep -Eqs '^[[:space:]]*vm[./]swappiness[[:space:]]*=' -- "$f" || continue
		real=$(readlink -f -- "$f" 2>/dev/null || printf '%s' "$f")
		[[ $seen == *$'\n'"$real"$'\n'* ]] && continue
		seen+="$real"$'\n'
		printf '%s\n' "$f"
	done
}

# is_volatile_path PATH -- does PATH, with symlinks followed, lead into a place
# that is emptied at boot (/run, /tmp, /dev/shm)?
is_volatile_path() {
	local real
	real=$(readlink -f -- "$1" 2>/dev/null) || return 0
	case $real in
	/run/* | /tmp/* | /dev/shm/*) return 0 ;;
	esac
	return 1
}

# SYSCTL_READ_PREFIX -- a command to put in front of cat when reading a file, set
# by a caller that is not root (the checker sets it to sudo -n): a sysctl file
# may well be mode 0600.
SYSCTL_READ_PREFIX=()

# file_assigns FILE -- print the value of the LAST uncommented
# "vm.swappiness = N" line in FILE, if there is one.
file_assigns() {
	local line val=""
	while IFS= read -r line || [[ -n $line ]]; do
		if [[ $line =~ $SYSCTL_ASSIGN_RE ]]; then val=${BASH_REMATCH[1]}; fi
	done < <(${SYSCTL_READ_PREFIX[@]+"${SYSCTL_READ_PREFIX[@]}"} cat -- "$1" 2>/dev/null || true)
	[[ -z $val ]] || printf '%s\n' "$val"
}

# persistent_setting_for VALUE -- 0 if some file that would still be read after a
# reboot ends up setting vm.swappiness to VALUE, printing which. Files whose real
# path is in a volatile place are not counted, however they are reached.
persistent_setting_for() {
	local f
	for f in "${SYSCTL_PERSISTENT_FILES[@]}"; do
		[[ -f $f ]] || continue
		if is_volatile_path "$f"; then continue; fi
		if [[ $(file_assigns "$f") == "$1" ]]; then
			printf '%s\n' "$f"
			return 0
		fi
	done
	return 1
}
