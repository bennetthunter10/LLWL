#!/usr/bin/env bash
#
# exam/exam.sh -- take the Learning Linux With Luke exam, or replay your misses.
#
#     exam/exam.sh [--mode open|closed|live] [--count N] [--topics a,b]
#                  [--scope taught|new] [--difficulty 1-3] [--type mc,task,written]
#                  [--seed N] [--missed]
#     exam/exam.sh review RESULTS.tsv
#     exam/exam.sh cleanup
#
# Answers are read from standard input, so a test can pipe them in. Run it as
# your normal user: it never needs root and refuses to run as root. It makes no
# network calls and installs nothing.
#
# Test seams (environment): EXAM_BANK and EXAM_RESULTS move the question bank
# and the results directory; EXAM_UNAME stands in for `uname -s`; EXAM_TASK_LIB
# names the hands-on task runtime to source; EXAM_FAKE_ROOT=1 pretends to be root;
# EXAM_OS_RELEASE stands in for /etc/os-release.

set -euo pipefail

EXAM_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/exam-common.sh
source "$EXAM_DIR/lib/exam-common.sh"

# The hands-on task runtime (exam-task.sh) provides the real versions of these
# four. Until it is sourced they are stubs, so a run of multiple choice
# questions works without it. task_run returns 0 for a pass, 1 for a fail and
# anything else for "could not run"; task_finish tears that task down.
task_session_start() { return 0; }
task_session_end() { return 0; }
task_finish() { return 0; }
task_run() {
	info "hands-on tasks are not available in this build."
	return 3
}

TASK_LIB=${EXAM_TASK_LIB:-$EXAM_DIR/lib/exam-task.sh}
if [[ -f $TASK_LIB ]]; then
	# shellcheck source=lib/exam-task.sh
	source "$TASK_LIB"
fi

# ---------------------------------------------------------------------------
# Settings, filled in by parse_args and validate_args
# ---------------------------------------------------------------------------

MODE=open COUNT="" TOPICS="" SCOPE="" DIFFICULTY="" TYPES="" SEED="" MISSED=""
TASK_CAP=0 NO_TASKS=0

# State of the run in progress. DONE_N is how many questions are finished, so
# on an interrupt everything from QS[DONE_N] on is still to be recorded.
QS=()
TSV=""
DONE_N=0
CUR_CONF=-
CRIT=0 PENDING=0
TASK_STARTED=0 TASK_ENDED=0 TASK_BROKEN=0
Q="" QID="" QTYPE="" QSCOPE=""
REPLY_TEXT="" CHOICE=""

usage() {
	cat <<'USAGE'
Usage: exam.sh [flags]
       exam.sh review RESULTS.tsv
       exam.sh cleanup

Flags:
  --mode open|closed|live   open: notes allowed, feedback after every answer (default)
                            closed: no notes, feedback only at the end
                            live: with Bennett, hands-on feedback at once, the rest at the end
  --count N                 how many questions (open 25, closed 20, live 15)
  --topics a,b              only these topics
  --scope taught|new        only questions the labs taught, or only new ones
  --difficulty 1|2|3        only this difficulty
  --type mc,task,written    only these kinds of question
  --seed N                  repeat a draw (the seed is printed at the start)
  --missed                  quiz yourself on questions you missed before
  -h, --help                this text

exam.sh review RESULTS.tsv replays every miss from an earlier run.
exam.sh cleanup tears down hands-on tasks an exam that did not finish left set up.
USAGE
}

usage_error() {
	printf 'exam.sh: %s\ntry: exam.sh --help\n' "$1" >&2
	exit 2
}

parse_args() {
	while (($# > 0)); do
		case $1 in
		-h | --help)
			usage
			exit 0
			;;
		--missed)
			MISSED=1
			shift
			;;
		--mode | --count | --topics | --scope | --difficulty | --type | --seed)
			(($# >= 2)) || usage_error "$1 needs a value"
			case $1 in
			--mode) MODE=$2 ;;
			--count) COUNT=$2 ;;
			--topics) TOPICS=$2 ;;
			--scope) SCOPE=$2 ;;
			--difficulty) DIFFICULTY=$2 ;;
			--type) TYPES=$2 ;;
			--seed) SEED=$2 ;;
			esac
			shift 2
			;;
		*) usage_error "unknown flag or argument '$1'" ;;
		esac
	done
}

# Positive integers of up to nine digits: arithmetic stays safe.
is_positive_int() { [[ $1 =~ ^[1-9][0-9]{0,8}$ ]]; }

validate_args() {
	local items item
	case $MODE in
	open | closed | live) ;;
	*) usage_error "--mode wants open, closed or live, not '$MODE'" ;;
	esac
	if [[ -n $COUNT ]] && ! is_positive_int "$COUNT"; then
		usage_error "--count wants a positive whole number, not '$COUNT'"
	fi
	if [[ -n $SEED ]] && ! is_positive_int "$SEED"; then
		usage_error "--seed wants a positive whole number, not '$SEED'"
	fi
	case $DIFFICULTY in
	"" | 1 | 2 | 3) ;;
	*) usage_error "--difficulty wants 1, 2 or 3, not '$DIFFICULTY'" ;;
	esac
	case $SCOPE in
	"" | taught | new) ;;
	*) usage_error "--scope wants taught or new, not '$SCOPE'" ;;
	esac
	if [[ -n $TYPES ]]; then
		if [[ $TYPES == ,* || $TYPES == *, || $TYPES == *,,* ]]; then
			usage_error "--type has an empty item: '$TYPES'"
		fi
		IFS=, read -r -a items <<<"$TYPES"
		for item in "${items[@]}"; do
			case $item in
			mc | task | written) ;;
			*) usage_error "--type wants mc, task or written, not '$item'" ;;
			esac
		done
	fi
}

# The default length for the mode; --count changes only the count.
apply_defaults() {
	local count
	case $MODE in
	open) count=25 TASK_CAP=4 ;;
	closed) count=20 TASK_CAP=3 ;;
	live) count=15 TASK_CAP=2 ;;
	esac
	if [[ -z $COUNT ]]; then COUNT=$count; fi
	if [[ -z $SEED ]]; then SEED=$(($(date +%s) % 99999 + 1)); fi
}

# Hands-on tasks need Linux. Anywhere else, drop task from the type filter.
drop_tasks_off_linux() {
	local items item kept=""
	[[ ${EXAM_UNAME:-$(uname -s)} != Linux ]] || return 0
	NO_TASKS=1
	if [[ -z $TYPES ]]; then
		TYPES=mc,written
		return 0
	fi
	IFS=, read -r -a items <<<"$TYPES"
	for item in "${items[@]}"; do
		[[ $item == task ]] && continue
		kept+=${kept:+,}$item
	done
	[[ -n $kept ]] || usage_error "hands-on tasks need Linux, and --type asked for nothing else"
	TYPES=$kept
}

refuse_root() {
	if [[ $EUID -eq 0 || ${EXAM_FAKE_ROOT:-0} == 1 ]]; then
		die "run this as your normal user, not with sudo -- it tests what YOU can do"
	fi
}

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

# need_bank -- settle EXAM_BANK, and stop with status 2 if there is no such directory.
need_bank() {
	EXAM_BANK=${EXAM_BANK:-$EXAM_DIR/bank}
	if [[ ! -d $EXAM_BANK ]]; then
		printf 'exam.sh: no question bank at %s\n' "$EXAM_BANK" >&2
		exit 2
	fi
}

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# find_q QID -- the .q path of a question id, or nothing.
find_q() {
	bank_questions "$EXAM_BANK" | awk -v want="$1" '
		{ name = $0; sub(/.*\//, "", name); sub(/\.q$/, "", name) }
		!found && name == want { print; found = 1 }
	' || true
}

# kfield Q FIELD -- a field of the question's .key file, empty if there is none.
kfield() {
	local key
	key=$(key_path "$1")
	[[ -f $key ]] || return 0
	key_field "$key" "$2"
}

# load_q PATH -- set Q QID QTYPE QSCOPE for a question.
load_q() {
	Q=$1
	QID=$(q_id "$Q")
	QTYPE=$(q_field "$Q" type)
	QSCOPE=$(q_field "$Q" scope)
}

# q_recordable -- does the loaded question have a type and scope a row can hold?
q_recordable() {
	case $QTYPE in mc | task | written) ;; *) return 1 ;; esac
	case $QSCOPE in taught | new) ;; *) return 1 ;; esac
}

show_links() { q_links "$1" | sed 's/^/Learn more: /'; }

show_why() {
	local why
	why=$(kfield "$1" why)
	if [[ -n $why ]]; then printf 'why: %s\n' "$why"; fi
}

# show_miss Q PICKED -- why a wrong pick is tempting, from the .key file.
show_miss() {
	local miss
	[[ $2 == [a-e] ]] || return 0
	miss=$(kfield "$1" "miss-$2")
	if [[ -n $miss ]]; then printf 'misconception (%s): %s\n' "$2" "$miss"; fi
}

# ---------------------------------------------------------------------------
# Recording, and the ways a run ends
#
# A signal handler must never run between a row being written and DONE_N being
# counted, or that question would be recorded twice: record holds CRIT while it
# works, and on_int waits for it.
# ---------------------------------------------------------------------------

# record RESULT CONFIDENCE ANSWER -- write the row for the loaded question.
record() {
	CRIT=1
	result_append "$TSV" "$QID" "$QTYPE" "$QSCOPE" "$1" "$2" "$3"
	DONE_N=$((DONE_N + 1))
	CRIT=0
	if ((PENDING)); then on_int; fi
}

# record_remaining -- every question not yet recorded, as unanswered (written
# questions asked-discuss, tasks skipped). The one in progress keeps any
# confidence the user had already given.
record_remaining() {
	local conf=$CUR_CONF
	while ((DONE_N < ${#QS[@]})); do
		load_q "${QS[$DONE_N]}"
		if q_recordable; then
			case $QTYPE in
			written) record asked-discuss - - ;;
			task) record skipped - - ;;
			*) record unanswered "$conf" - ;;
			esac
		else
			DONE_N=$((DONE_N + 1))
		fi
		conf=-
	done
}

# abort_run CODE MESSAGE -- the end for EOF (0) and for Ctrl-C (130).
abort_run() {
	trap '' INT
	PENDING=0
	record_remaining
	printf '\n%s\n' "$2"
	write_md
	printf 'partial results saved: %s\n' "$TSV"
	exit "$1"
}

on_int() {
	if ((CRIT)); then
		PENDING=1
		return 0
	fi
	abort_run 130 "interrupted - recording the rest as unanswered."
}

# cleanup -- on every exit path. The task session ends once, and only if it began.
# From here on INT, TERM and HUP are ignored, by this shell and by the teardowns
# it starts (an ignored signal stays ignored in a child): a Ctrl-C now would kill
# a teardown half way and leave the rest of them unrun.
cleanup() {
	trap '' INT TERM HUP
	if ((TASK_STARTED && !TASK_ENDED)); then
		TASK_ENDED=1
		task_session_end || true
	fi
}

# ask PROMPT -- read one reply into REPLY_TEXT, trimmed. End of input ends the run.
ask() {
	local line=""
	printf '%s' "$1"
	if ! IFS= read -r line && [[ -z $line ]]; then
		printf '\n'
		abort_run 0 "end of input - recording the rest as unanswered."
	fi
	line=${line%$'\r'}
	# Piped answers are not echoed by a terminal, so echo them for the transcript.
	if [[ ! -t 0 ]]; then printf '%s\n' "$line"; fi
	line=${line#"${line%%[![:space:]]*}"}
	line=${line%"${line##*[![:space:]]}"}
	REPLY_TEXT=$line
}

# ask_choice PROMPT "v1 v2 ..." -- up to three tries. CHOICE is the lower-case
# reply, or empty when all three were bad.
ask_choice() {
	local tries=0 reply
	CHOICE=""
	while ((tries < 3)); do
		ask "$1"
		reply=$(lower "$REPLY_TEXT")
		if [[ -n $reply && $reply != *" "* ]]; then
			case " $2 " in
			*" $reply "*)
				CHOICE=$reply
				return 0
				;;
			esac
		fi
		tries=$((tries + 1))
		if ((tries < 3)); then printf 'please enter one of: %s\n' "$2"; fi
	done
}

# ---------------------------------------------------------------------------
# The three kinds of question
# ---------------------------------------------------------------------------

show_question() {
	printf '\nQuestion %d/%d  [%s · %s · %s]\n' "$1" "${#QS[@]}" "$(q_field "$Q" topic)" "$QTYPE" "$QSCOPE"
	q_text "$Q"
}

ask_mc() {
	local letters last conf answer picked result
	letters=$(q_choices "$Q" | cut -c1 | tr '\n' ' ')
	letters=${letters% }
	last=${letters##* }
	q_choices "$Q"
	CUR_CONF=-
	ask_choice "confidence (1-3)? " "1 2 3"
	if [[ -z $CHOICE ]]; then
		record unanswered - -
		mc_feedback ""
		return 0
	fi
	conf=$CHOICE
	CUR_CONF=$conf
	ask_choice "answer (a-$last)? " "$letters"
	if [[ -z $CHOICE ]]; then
		record unanswered "$conf" -
		mc_feedback ""
		return 0
	fi
	picked=$CHOICE
	answer=$(lower "$(kfield "$Q" answer)")
	result=wrong
	if [[ $picked == "$answer" ]]; then result=correct; fi
	record "$result" "$conf" "$picked"
	mc_feedback "$picked"
}

# mc_feedback PICKED -- open mode only: the verdict, why, the misconception, links.
mc_feedback() {
	[[ $MODE == open ]] || return 0
	show_verdict "$Q" "$1"
	show_why "$Q"
	show_miss "$Q" "$1"
	show_links "$Q"
}

# show_verdict Q PICKED -- the check or cross line for a multiple choice question.
show_verdict() {
	local answer
	answer=$(lower "$(kfield "$1" answer)")
	if [[ -n $2 && $2 == "$answer" ]]; then
		printf '%s✔ correct%s\n' "$C_GREEN" "$C_OFF"
	else
		printf '%s✘ the answer is %s%s\n' "$C_RED" "$answer" "$C_OFF"
	fi
}

# warn_untested_os -- before the first task: the tasks were tested on Ubuntu
# 24.04 only, and say so anywhere else.
warn_untested_os() {
	local f=${EXAM_OS_RELEASE:-/etc/os-release} id="" ver=""
	if [[ -r $f ]]; then
		id=$(sed -n 's/^ID=//p' "$f" | tr -d '"' | sed -n 1p)
		ver=$(sed -n 's/^VERSION_ID=//p' "$f" | tr -d '"' | sed -n 1p)
	fi
	[[ $id == ubuntu && $ver == 24.04 ]] && return 0
	warn "tested on Ubuntu 24.04; hands-on tasks may behave differently here (for example newer Ubuntu ships sudo-rs)"
}

ask_task() {
	local rc=0 result verdict
	if ((!TASK_STARTED)); then
		TASK_STARTED=1
		warn_untested_os
		if ! task_session_start; then TASK_BROKEN=1; fi
	fi
	if ((TASK_BROKEN)); then
		info "the task session could not start, skipping this one."
		record skipped - -
		return 0
	fi
	task_run "$Q" || rc=$?
	case $rc in
	0) result=correct verdict=PASS ;;
	1) result=wrong verdict=FAIL ;;
	*)
		info "this task could not run (status $rc), skipping it."
		record skipped - -
		task_finish || true
		return 0
		;;
	esac
	record "$result" - -
	# Each task is torn down once it has its verdict (in live mode, once it has
	# been talked through), not at the end of the exam.
	if [[ $MODE == closed ]]; then
		task_finish || true
		return 0
	fi
	if [[ $verdict == PASS ]]; then
		printf '%s%s%s\n' "$C_GREEN" "$verdict" "$C_OFF"
	else
		printf '%s%s%s\n' "$C_RED" "$verdict" "$C_OFF"
	fi
	if [[ $MODE == open ]]; then
		show_why "$Q"
		show_links "$Q"
	else
		ask "Talk me through what you did - press Enter when done. "
	fi
	task_finish || true
}

ask_written() {
	ask "press Enter when you have discussed it "
	ask_choice "[p]ass / [d]iscuss? " "p d"
	if [[ $CHOICE == p ]]; then
		record asked-pass - -
	else
		record asked-discuss - -
	fi
}

run_questions() {
	local i=0
	while ((i < ${#QS[@]})); do
		load_q "${QS[$i]}"
		i=$((i + 1))
		if ! q_recordable; then
			warn "skipping $QID: it has no usable type or scope (run tools/lint-bank.sh)"
			DONE_N=$((DONE_N + 1))
			continue
		fi
		show_question "$i"
		case $QTYPE in
		mc) ask_mc ;;
		task)
			CUR_CONF=-
			ask_task
			;;
		written)
			CUR_CONF=-
			ask_written
			;;
		esac
	done
}

# ---------------------------------------------------------------------------
# Reviewing: the end of a closed run, and exam.sh review
# ---------------------------------------------------------------------------

# review_one Q TYPE RESULT ANSWER -- show a question the way a debrief wants it.
review_one() {
	local q=$1 type=$2 result=$3 ans=$4 picked="" follow
	printf '\n%s  [%s]\n' "$(q_id "$q")" "$(q_field "$q" topic)"
	q_text "$q"
	case $type in
	mc)
		q_choices "$q"
		if [[ $ans != - ]]; then picked=$ans; fi
		printf 'you picked: %s\n' "${picked:-nothing}"
		if [[ -n $picked && $picked == "$(lower "$(kfield "$q" answer)")" ]]; then
			printf '%s✔ correct%s\n' "$C_GREEN" "$C_OFF"
		else
			printf '%s✘ wrong%s\n' "$C_RED" "$C_OFF"
		fi
		printf 'correct answer: %s\n' "$(lower "$(kfield "$q" answer)")"
		show_why "$q"
		show_miss "$q" "$picked"
		show_links "$q"
		;;
	task)
		case $result in
		correct) echo "PASS" ;;
		wrong) echo "FAIL" ;;
		*) echo "skipped" ;;
		esac
		show_why "$q"
		show_links "$q"
		;;
	written)
		printf 'model: %s\n' "$(kfield "$q" model)"
		follow=$(kfield "$q" follow-up)
		if [[ -n $follow ]]; then
			printf '%s\n' "$follow" | awk '
				{
					n = split($0, part, / [|] /)
					for (i = 1; i <= n; i++) {
						gsub(/^[ \t]+|[ \t]+$/, "", part[i])
						if (part[i] != "") print "follow-up: " part[i]
					}
				}'
		fi
		show_links "$q"
		;;
	esac
}

# review_rows TSV all|misses -- review_one for the rows of a results file. The
# misses are the wrong and unanswered rows and the written ones to discuss.
review_rows() {
	local tsv=$1 which=$2 qid type result ans q shown=0
	while IFS=$'\t' read -r qid type _ result _ _ ans; do
		[[ $qid != qid && -n $ans ]] || continue
		if [[ $which == misses ]]; then
			case $result in wrong | unanswered | asked-discuss) ;; *) continue ;; esac
		fi
		q=$(find_q "$qid")
		if [[ -z $q ]]; then
			printf 'skipping %s: it is not in the bank any more\n' "$qid"
			continue
		fi
		review_one "$q" "$type" "$result" "$ans"
		shown=$((shown + 1))
	done <"$tsv"
	if ((shown == 0)) && [[ $which == misses ]]; then echo "nothing to replay - no misses."; fi
}

review_main() {
	(($# == 1)) || usage_error "review wants exactly one results file"
	[[ -f $1 && -r $1 ]] || usage_error "cannot read results file '$1'"
	refuse_root
	need_bank
	review_rows "$1" misses
}

# cleanup_main -- exam.sh cleanup: tear down what an exam that never finished
# (kill -9, a crash, power lost) left set up. Exit 0 when nothing is left over.
cleanup_main() {
	(($# == 0)) || usage_error "cleanup takes no arguments"
	refuse_root
	if [[ ${EXAM_UNAME:-$(uname -s)} != Linux ]]; then
		printf 'exam.sh: cleanup is for Linux, where hands-on tasks run\n' >&2
		exit 2
	fi
	need_bank
	export EXAM_BANK
	if ! declare -F task_recover_stale >/dev/null; then
		die "the hands-on task runtime is missing, so there is nothing it could clean up"
	fi
	if ! task_state_dir_ok; then
		die "EXAM_STATE_DIR is not a directory this exam may use: '$EXAM_STATE_DIR'"
	fi
	if ! task_recover_stale; then exit 1; fi
	if ((TASK_STALE_FOUND == 0)); then
		info "Nothing to clean up: no exam was left unfinished."
	else
		info "Done: everything those exams set up is gone."
	fi
}

# ---------------------------------------------------------------------------
# The end of a run
# ---------------------------------------------------------------------------

# md_list_rows TSV RESULT... -- one "- qid (topic): first line of the prompt"
# bullet for each row of the TSV whose result is one of the RESULTs. Ids that
# are not in the bank are left out.
md_list_rows() {
	local tsv=$1 qid result q first
	shift
	while IFS=$'\t' read -r qid _ _ result _; do
		case " $* " in *" $result "*) ;; *) continue ;; esac
		q=$(find_q "$qid")
		[[ -n $q ]] || continue
		first=$(q_text "$q" | sed -n 1p)
		printf -- '- %s (%s): %s\n' "$qid" "$(q_field "$q" topic)" "$first"
	done <"$tsv"
}

# write_md -- the summary beside the TSV, for the notes folder.
write_md() {
	local md=${TSV%.tsv}.md
	{
		printf '# Exam results — %s, seed %s, %s\n\n' "$MODE" "$SEED" "$(date +%Y-%m-%d)"
		printf '```\n'
		report_summary "$TSV" "$EXAM_BANK"
		printf '```\n\n## Questions missed\n\n'
		md_list_rows "$TSV" wrong unanswered
		printf '\n## To discuss\n\n'
		md_list_rows "$TSV" asked-discuss
	} >"$md"
}

finish_run() {
	section "Results"
	report_summary "$TSV" "$EXAM_BANK"
	case $MODE in
	closed)
		section "Review"
		review_rows "$TSV" all
		;;
	live)
		printf '\nTo replay your misses:  %q review %q\n' "$0" "$TSV"
		;;
	esac
	write_md
	printf '\nsaved: %s\n       %s\n' "$TSV" "${TSV%.tsv}.md"
}

# ---------------------------------------------------------------------------

main() {
	local drawn rc=0 line

	trap cleanup EXIT
	if [[ ${1:-} == review ]]; then
		shift
		review_main "$@"
		return 0
	fi
	if [[ ${1:-} == cleanup ]]; then
		shift
		cleanup_main "$@"
		return 0
	fi
	parse_args "$@"
	validate_args
	apply_defaults
	drop_tasks_off_linux
	refuse_root

	need_bank
	EXAM_RESULTS=${EXAM_RESULTS:-$EXAM_DIR/results}
	export EXAM_BANK EXAM_RESULTS EXAM_MODE=$MODE EXAM_COUNT=$COUNT EXAM_TASK_CAP=$TASK_CAP \
		EXAM_SEED=$SEED EXAM_TOPICS=$TOPICS EXAM_SCOPE=$SCOPE EXAM_DIFFICULTY=$DIFFICULTY \
		EXAM_TYPES=$TYPES EXAM_MISSED=$MISSED
	# Closed book: a task's check says nothing, so it cannot hint.
	if [[ $MODE == closed ]]; then export EXAM_TASK_QUIET=1; else unset EXAM_TASK_QUIET; fi

	drawn=$(draw_questions) || rc=$?
	if ((rc != 0)); then exit "$rc"; fi
	while IFS= read -r line; do
		[[ -n $line ]] || continue
		QS[${#QS[@]}]=$line
	done <<<"$drawn"

	TSV=$(results_path "$EXAM_RESULTS" "$MODE" "$SEED")
	trap on_int INT

	printf 'mode: %s\n' "$MODE"
	printf 'seed: %s\n' "$SEED"
	# The cap is only worth naming when the draw holds a task at all.
	if [[ -n $(for line in "${QS[@]}"; do [[ $(q_field "$line" type) != task ]] || echo t; done) ]]; then
		printf 'questions: %d (up to %d hands-on tasks)\n' "${#QS[@]}" "$TASK_CAP"
	else
		printf 'questions: %d\n' "${#QS[@]}"
	fi
	printf 'about %d minutes\n' "$(estimate_minutes "${QS[@]}")"
	printf 'results: %s\n' "$TSV"
	if ((NO_TASKS)); then info "hands-on tasks need Linux, skipping them"; fi
	case $MODE in
	open) info "open book: notes are fine, and you see feedback after every answer." ;;
	closed) info "closed book: no notes, and no feedback until the end." ;;
	live) info "live: talk it through. Hands-on tasks show pass or fail at once, the rest waits." ;;
	esac

	run_questions
	finish_run
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
