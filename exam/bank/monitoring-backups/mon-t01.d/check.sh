#!/usr/bin/env bash
#
# Exam task mon-t01 -- checker. Run as yourself, not with sudo.
#
# Behavioural: it starts the unit itself and looks at what came out. Making the
# unit "succeed" some other way fails the last questions: a replaced ExecStart
# fails the first, an edited script or data file fails the checksums, and a unit
# that exits 0 without doing the work leaves no fresh report with the right
# totals, written by the right account.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../../exercises/lib/common.sh
source "$HERE/../../../../exercises/lib/common.sh"

SVC=llwl-exam-reporter
TASKDIR=${EXAM_STATE_DIR:-/var/lib/llwl-exam}/mon-t01
SCRIPT=$TASKDIR/report.sh
REPORT=$TASKDIR/out/report.txt
UNIT=llwl-exam-report.service

need_linux
need_cmd systemctl
need_cmd sha256sum
refuse_root

# Starting a system service needs root.
if ! sudo -n true 2>/dev/null; then
	info "This checker has to start a system service, so it needs sudo once."
	sudo -v || die "no sudo available"
fi

section "the report job $UNIT"

# --- is it still the same job -------------------------------------------------

load=$(systemctl show --property=LoadState --value -- "$UNIT" 2>/dev/null || true)
if [[ $load == loaded ]]; then
	pass "$UNIT is a loaded unit"
else
	fail "$UNIT is not a loaded unit any more (it is ${load:-unknown})"
	finish || exit 1
fi

# The unit must run the job script and nothing else: ExecStart's argument vector,
# as systemd parsed it, is the script or "bash <script>" exactly, and there is
# one ExecStart. A substring match would let "/bin/true # <script>" through.
# (The property goes into a variable first: grep -q in a pipeline can make the
# writer die of SIGPIPE, which pipefail then reports as a failure.)
execstart=$(systemctl show --property=ExecStart --value -- "$UNIT" 2>/dev/null || true)
argv_re='argv\[\]=([^;]*) ; ignore_errors='
entries=$(grep -o 'argv\[\]=' <<<"$execstart" | wc -l | tr -d ' ' || true)
argv=""
if [[ $execstart =~ $argv_re ]]; then argv=${BASH_REMATCH[1]}; fi
case $argv in
"$SCRIPT" | "bash $SCRIPT" | "/bin/bash $SCRIPT" | "/usr/bin/bash $SCRIPT" | "/usr/bin/env bash $SCRIPT") ok=yes ;;
*) ok=no ;;
esac
if [[ $ok == yes && $entries == 1 ]]; then
	pass "$UNIT still runs $SCRIPT"
else
	fail "$UNIT does not run $SCRIPT, and only that, any more"
fi

if (cd -- "$TASKDIR" && sha256sum --check --status checksums.sha256) 2>/dev/null; then
	pass "the job script and its data file are unchanged"
else
	fail "the job script or its data file ($TASKDIR/report.sh, data/input.csv) has been changed or removed"
fi

# --- run it ------------------------------------------------------------------

started=$(date +%s)
start_rc=0
timeout 60 sudo -n systemctl start -- "$UNIT" >/dev/null 2>&1 || start_rc=$?
result=$(systemctl show --property=Result --value -- "$UNIT" 2>/dev/null || true)
if ((start_rc == 0)) && [[ $result == success ]]; then
	pass "starting $UNIT worked (result: $result)"
else
	fail "starting $UNIT did not work (exit status $start_rc, result: ${result:-unknown})"
fi

# --- what it produced ---------------------------------------------------------

if [[ ! -f $REPORT ]]; then
	fail "$REPORT does not exist"
	finish || exit 1
fi

gen=$(sed -n 's/^generated_at=\([0-9][0-9]*\)$/\1/p' "$REPORT" | head -n 1)
if [[ -n $gen ]] && ((gen >= started)); then
	pass "$REPORT was written just now"
else
	fail "$REPORT was not written by this run (it is stale, or has no timestamp)"
fi

if [[ -r $TASKDIR/expected.txt ]] && [[ $(grep -v '^generated_at=' "$REPORT") == "$(cat "$TASKDIR/expected.txt")" ]]; then
	pass "$REPORT has the totals the real data gives"
else
	fail "$REPORT does not have the totals the real data gives"
fi

if [[ $(user_of "$REPORT") == "$SVC" ]]; then
	pass "$REPORT belongs to $SVC, the account the job runs as"
else
	fail "$REPORT belongs to $(user_of "$REPORT"), not to $SVC"
fi

finish
