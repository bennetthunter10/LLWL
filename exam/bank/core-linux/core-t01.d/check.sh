#!/usr/bin/env bash
#
# Exam task core-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it does not read the mode and compare a number. It has each
# teammate create a file in the directory and asks whether the other can write
# it, then asks whether somebody outside the team can create one. Opening the
# directory to everybody, deleting the group or swapping primary groups each
# fail one of those questions.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"

GROUP=llwl-exam-team
U1=llwl-exam-u1
U2=llwl-exam-u2
DIR=/srv/llwl-exam-team
OUTSIDER=nobody

need_linux
refuse_root

# Everything here asks what OTHER accounts can do, and that needs root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to test what other accounts can do, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

section "shared team directory $DIR"

PROBE=$DIR/.llwl-exam-probe-$$
cleanup() { sudo -n rm -f -- "$PROBE" 2>/dev/null || true; }
trap cleanup EXIT

# --- what has to exist ------------------------------------------------------

exists=yes
if getent group "$GROUP" >/dev/null; then
	pass "group $GROUP exists"
else
	fail "there is no group called $GROUP any more"
	exists=no
fi
for u in "$U1" "$U2"; do
	if ! user_exists "$u"; then
		fail "there is no account called $u any more"
		exists=no
	elif [[ " $(id -nG "$u") " == *" $GROUP "* ]]; then
		pass "$u is a member of $GROUP"
	else
		fail "$u is not a member of $GROUP"
		exists=no
	fi
done
if [[ ! -d $DIR ]]; then
	fail "$DIR is not a directory any more"
	exists=no
fi
if [[ $exists == no ]]; then
	finish || exit 1
fi

# --- files made from now on --------------------------------------------------

# One file made by $1 in the directory, then asked about: is it in the team's
# group, and can $2 write to it? The file is made under umask 002, the umask an
# Ubuntu login gives an account with its own group: under sudo's forced 022 no
# directory setting could ever let the other account write it.
try_pair() {
	local maker=$1 other=$2 g
	cleanup
	if ! as_user "$maker" sh -c 'umask 002 && : >"$1"' _ "$PROBE" 2>/dev/null; then
		fail "$maker cannot create a file in $DIR"
		return 0
	fi
	g=$(sudo -n stat -c '%G' -- "$PROBE" 2>/dev/null || true)
	if [[ $g == "$GROUP" ]]; then
		# One way to fool the probe: the team may simply BE the maker's own
		# group, which gives the right answer for them and for nobody else.
		# That case is detectable, so ask the directory for what is missing.
		if [[ $g == "$(id -gn "$maker")" ]] && ! has_bits "$(mode_of "$DIR")" 2000; then
			fail "a file $maker creates comes out group $g only because that is $maker's own group; $other's would not"
		else
			pass "a file $maker creates in $DIR is group $GROUP"
		fi
	else
		fail "a file $maker creates in $DIR is group ${g:-unknown}, not $GROUP"
	fi
	if as_user "$other" sh -c ': >>"$1"' _ "$PROBE" 2>/dev/null; then
		pass "$other can write to the file $maker just created"
	else
		fail "$other cannot write to the file $maker just created"
	fi
	cleanup
}
try_pair "$U1" "$U2"
try_pair "$U2" "$U1"

# --- everyone else -----------------------------------------------------------

if ! user_exists "$OUTSIDER"; then
	fail "the account $OUTSIDER used to test outsiders is missing, so nothing outside the team can be tried"
elif can_user_create "$OUTSIDER" "$DIR" || can_user_write "$OUTSIDER" "$DIR"; then
	fail "$OUTSIDER, who is not in $GROUP, can write to $DIR"
else
	pass "$OUTSIDER, who is not in $GROUP, cannot write to $DIR"
fi

finish
