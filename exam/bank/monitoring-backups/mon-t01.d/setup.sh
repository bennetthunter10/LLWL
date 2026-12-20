#!/usr/bin/env bash
#
# Exam task mon-t01 -- setup. Runs as root, through the exam runner.
#
# Plants a report job that fails for a reason only its own log line explains:
#
#   * llwl-exam-reporter, a system account with no login shell, runs the job;
#   * the job is a small script that sums a column of a CSV file and writes the
#     result, with a timestamp, to out/report.txt;
#   * llwl-exam-report.service is Type=oneshot, runs the script as that account
#     and reads REPORT_INPUT from /etc/llwl-exam-report.env;
#   * the environment file names inputs.csv, and the data is in input.csv. The
#     script says so in one line on stderr, which lands in the journal.
#
# Setup runs the unit once, so that the failure is in the journal and the unit
# is "failed", the way it would be on the morning after.
#
# Everything is recorded in the manifest before it is created, including the
# places "systemctl edit" would put a drop-in. Idempotent: from a solved task it
# removes the old output and any drop-in, writes the environment file back as it
# was and fails the unit again. It refuses to touch anything it did not make.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
# shellcheck source=../../../lib/task-common.sh
source "$HERE/../../../lib/task-common.sh"

SVC=llwl-exam-reporter
TASKDIR=$EXAM_STATE_DIR/mon-t01
SCRIPT=$TASKDIR/report.sh
DATADIR=$TASKDIR/data
OUTDIR=$TASKDIR/out
ENVFILE=/etc/llwl-exam-report.env
UNIT=llwl-exam-report.service
UNIT_FILE=/etc/systemd/system/$UNIT
# Where an edit of this unit can land besides the unit file itself.
EDIT_PATHS=(
	"$UNIT_FILE.d"
	"/run/systemd/system/$UNIT"
	"/run/systemd/system/$UNIT.d"
)

need_linux
need_root
need_cmd systemctl
need_cmd useradd
need_cmd sha256sum

# ---------------------------------------------------------------------------
# What here is already somebody else's? Decided before anything is created.
# ---------------------------------------------------------------------------

if getent passwd "$SVC" >/dev/null && ! task_manifest_has user "$SVC"; then
	die "an account named $SVC already exists and this task did not create it. Rename or remove it, then start the task again."
fi
if getent group "$SVC" >/dev/null && ! getent passwd "$SVC" >/dev/null && ! task_manifest_has group "$SVC"; then
	die "a group named $SVC already exists. Rename or remove it, then start the task again."
fi
for p in "$TASKDIR" "$ENVFILE" "$UNIT_FILE" "${EDIT_PATHS[@]}"; do
	if [[ -e $p || -L $p ]] && ! task_manifest_has path "$p"; then
		die "$p already exists and this task did not create it. Move it aside, then start the task again."
	fi
done
if [[ -L $TASKDIR ]] || { [[ -e $TASKDIR ]] && [[ ! -d $TASKDIR ]]; }; then
	die "$TASKDIR is not a plain directory. Move it aside, then start the task again."
fi
fragment=$(systemctl show --property=FragmentPath --value -- "$UNIT" 2>/dev/null || true)
if [[ -n $fragment && $fragment != "$UNIT_FILE" ]]; then
	die "a unit called $UNIT is already defined in $fragment. Remove it, then start the task again."
fi

# ---------------------------------------------------------------------------
# A re-plant over a solved task: stop the unit and clear its failed state, drop
# whatever the earlier fix put beside the unit file, and remove the old output
# and data. Only what this task recorded is removed; the data and output
# directories are not recorded one by one, they belong to TASKDIR, which is.
# ---------------------------------------------------------------------------

systemctl stop -- "$UNIT" 2>/dev/null || true
systemctl reset-failed -- "$UNIT" 2>/dev/null || true
for p in "${EDIT_PATHS[@]}"; do
	if task_manifest_has path "$p" && task_path_allowed "$p" && task_parent_is_real "$p"; then
		rm -rf -- "$p"
	fi
done
if task_manifest_has path "$TASKDIR" && [[ -d $TASKDIR && ! -L $TASKDIR ]]; then
	rm -rf -- "$DATADIR" "$OUTDIR"
fi

# ---------------------------------------------------------------------------
# The account. Its own group is recorded first, so teardown (which walks the
# manifest backwards) removes the account and then, if userdel did not already,
# the group.
# ---------------------------------------------------------------------------

task_claim group "$SVC"
task_claim user "$SVC"
if ! getent passwd "$SVC" >/dev/null; then
	# The private group is made with the account, unless one is left from an
	# account this task made earlier (task_manifest_has vouched for it).
	if getent group "$SVC" >/dev/null; then group_arg=(--gid "$SVC"); else group_arg=(--user-group); fi
	useradd \
		--system \
		"${group_arg[@]}" \
		--no-create-home \
		--home-dir /nonexistent \
		--shell /usr/sbin/nologin \
		--comment "LLWL exam task account" \
		-- "$SVC"
fi

# ---------------------------------------------------------------------------
# The job, its data and the directory it writes to.
# ---------------------------------------------------------------------------

task_claim path "$TASKDIR"
[[ -d $TASKDIR ]] || mkdir -- "$TASKDIR"
chmod 0755 -- "$TASKDIR"
mkdir -- "$DATADIR" "$OUTDIR"
chmod 0755 -- "$DATADIR"
chown "$SVC:$SVC" -- "$OUTDIR"
chmod 0755 -- "$OUTDIR"

rm -f -- "$SCRIPT"
cat >"$SCRIPT" <<'REPORTER'
#!/usr/bin/env bash
# The nightly report: totals the second column of a CSV file (first line is a
# header) and writes the result, stamped, to out/report.txt beside this script.
# REPORT_INPUT names the file; the unit's environment file sets it.
set -euo pipefail

outdir=${0%/*}/out
input=${REPORT_INPUT:-}

if [[ -z $input ]]; then
	echo "llwl-exam-report: REPORT_INPUT is not set" >&2
	exit 1
fi
if [[ ! -e $input ]]; then
	printf 'llwl-exam-report: cannot read input file %s: No such file or directory\n' "$input" >&2
	exit 1
fi
if [[ ! -r $input ]]; then
	printf 'llwl-exam-report: cannot read input file %s: Permission denied\n' "$input" >&2
	exit 1
fi

tmp=$(mktemp "$outdir/.report.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf 'generated_at=%(%s)T\n' -1 >"$tmp"
awk -F, 'NR > 1 { rows++; total += $2 } END { printf "rows=%d\ntotal=%d\n", rows, total }' "$input" >>"$tmp"
chmod 0644 -- "$tmp"
mv -f -- "$tmp" "$outdir/report.txt"
echo "llwl-exam-report: wrote $outdir/report.txt"
REPORTER
chown root:root -- "$SCRIPT"
chmod 0755 -- "$SCRIPT"

cat >"$DATADIR/input.csv" <<'DATA'
region,amount
north,120
south,75
east,310
west,42
central,98
islands,215
DATA
chown root:root -- "$DATADIR/input.csv"
chmod 0644 -- "$DATADIR/input.csv"

# What the checker compares against, written here and readable by anyone because
# the checker is not root: the script and the data as planted, and the answer the
# real job gives for that data (rows=6, total=860, worked out by hand, not by
# running the job).
(cd -- "$TASKDIR" && sha256sum -- report.sh data/input.csv >checksums.sha256)
printf 'rows=6\ntotal=860\n' >"$TASKDIR/expected.txt"
chmod 0644 -- "$TASKDIR/checksums.sha256" "$TASKDIR/expected.txt"

# ---------------------------------------------------------------------------
# The environment file and the unit.
# ---------------------------------------------------------------------------

task_claim path "$ENVFILE"
rm -f -- "$ENVFILE"
cat >"$ENVFILE" <<ENVBODY
# Settings for llwl-exam-report.service
REPORT_INPUT=$DATADIR/inputs.csv
ENVBODY
chown root:root -- "$ENVFILE"
chmod 0644 -- "$ENVFILE"

task_claim path "$UNIT_FILE"
for p in "${EDIT_PATHS[@]}"; do
	task_claim path "$p"
done
rm -f -- "$UNIT_FILE"
cat >"$UNIT_FILE" <<UNITFILE
[Unit]
Description=LLWL exam task mon-t01 report

[Service]
Type=oneshot
User=$SVC
EnvironmentFile=$ENVFILE
ExecStart=/usr/bin/env bash $SCRIPT
UNITFILE
chown root:root -- "$UNIT_FILE"
chmod 0644 -- "$UNIT_FILE"
task_claim unit "$UNIT"
systemctl daemon-reload

# ---------------------------------------------------------------------------
# Run it once, so the journal holds the failure and the unit is "failed".
# ---------------------------------------------------------------------------

systemctl start -- "$UNIT" >/dev/null 2>&1 || true
result=$(systemctl show --property=Result --value -- "$UNIT" 2>/dev/null || true)
if [[ $result != exit-code ]]; then
	die "$UNIT ended with result '${result:-unknown}', not 'exit-code'; the task did not plant."
fi
