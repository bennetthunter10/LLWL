#!/usr/bin/env bash
#
# tools/test-exam.sh -- tests for exam/lib/exam-common.sh (parser, draw) and tools/lint-bank.sh.
#
#     tools/test-exam.sh
#
# Runs anywhere bash does, the Mac included (bash 3.2): the exam library avoids
# associative arrays, mapfile, GNU-only flags and the rest. It works on the
# small fixture bank in tools/fixtures/exam-bank (plus the broken one-rule
# questions in tools/fixtures/exam-bad) and touches nothing outside its own
# temporary files.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../exam/lib/exam-common.sh
source "$HERE/../exam/lib/exam-common.sh"

BANK=$HERE/fixtures/exam-bank
BAD=$HERE/fixtures/exam-bad
LINT=$HERE/lint-bank.sh
CRLF_Q=$BANK/alpha/fx-mc-1.q

TMP=$(mktemp -d "${TMPDIR:-/tmp}/llwl-exam-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

assert_eq() {
	local name=$1 expected=$2 actual=$3
	if [[ $expected == "$actual" ]]; then
		pass "$name"
	else
		fail "$name"
		note "expected: $expected"
		note "actual:   $actual"
	fi
}

test_q_field_first_colon() {
	assert_eq "q_field splits on the first colon only (links keeps https://)" \
		"https://example.com/a?x=1:2 | man exports(5)" "$(q_field "$CRLF_Q" links)"
}

# One carriage return or trailing space anywhere in these would change the string.
test_q_field_crlf() {
	local out crs
	# The fixture must really carry carriage returns, or this test proves nothing.
	crs=$(grep -c $'\r' "$CRLF_Q" || true)
	assert_eq "the CRLF fixture still contains carriage returns" yes \
		"$([[ $crs -gt 0 ]] && echo yes || echo no)"
	out=$(q_field "$CRLF_Q" difficulty; q_field "$CRLF_Q" topic; q_field "$CRLF_Q" links)
	assert_eq "q_field strips carriage returns and trailing spaces" \
		"1"$'\n'"alpha"$'\n'"https://example.com/a?x=1:2 | man exports(5)" "$out"
}

# The body of fx-mc-2 holds a line "id: nope"; it must never be returned, and a
# header key that is absent must come back empty.
test_q_field_ignores_body() {
	local file=$BANK/alpha/fx-mc-2.q
	assert_eq "q_field reads the header, not the body" \
		"fx-mc-2|" "$(q_field "$file" id)|$(q_field "$file" minutes)"
}

test_q_choices_and_text() {
	local file=$BANK/beta/fx-mc-5.q n text
	n=$(q_choices "$file" | wc -l | tr -d ' ')
	text=$(q_text "$file")
	assert_eq "q_choices gives 4 choices and q_text excludes them" \
		"4|b) ss -ltnp|Which command shows which process listens on TCP port 22?" \
		"$n|$(q_choices "$file" | sed -n 2p)|$text"
}

test_q_links_split() {
	assert_eq "q_links gives one link per line" \
		"https://example.com/a?x=1:2"$'\n'"man exports(5)" "$(q_links "$CRLF_Q")"
}

test_key_field_miss() {
	local key
	key=$(key_path "$BANK/alpha/fx-mc-1.q")
	assert_eq "key_path, key_field and task_dir read the right places" \
		"$BANK/alpha/fx-mc-1.key|a|thinks pwd inspects files, but it only prints the current directory|$BANK/beta/fx-t-2.d" \
		"$key|$(key_field "$key" answer)|$(key_field "$key" miss-b)|$(task_dir "$BANK/beta/fx-t-2.q")"
}

test_bank_questions_sorted_ignores_d_dirs() {
	local out n sorted from_d
	out=$(bank_questions "$BANK")
	n=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
	sorted=no
	[[ $out == "$(printf '%s\n' "$out" | LC_ALL=C sort)" ]] && sorted=yes
	from_d=$(printf '%s\n' "$out" | grep -c '\.d/' || true)
	assert_eq "bank_questions: 10 results, sorted, none from .d dirs" \
		"10|yes|0" "$n|$sorted|$from_d"
}

# ---------------------------------------------------------------------------
# tools/lint-bank.sh
# ---------------------------------------------------------------------------

# assert_lint NAME RULEDIR FILE MESSAGE -- linting exam-bad/RULEDIR must print
# exactly one line, "LINT <FILE under that dir>: MESSAGE", and exit 1.
assert_lint() {
	local name=$1 dir=$BAD/$2 out rc=0
	out=$("$LINT" "$dir" 2>/dev/null) || rc=$?
	assert_eq "$name" "1|LINT $dir/$3: $4" "$rc|$out"
}

test_lint_good_bank_clean() {
	local out rc=0
	out=$("$LINT" "$BANK" 2>/dev/null) || rc=$?
	assert_eq "lint: the fixture bank is clean (exit 0, no output)" "0|" "$rc|$out"
}

test_lint_missing_key() {
	assert_lint "lint: question without a .key file" missing-key alpha/x.q "missing .key file"
}

test_lint_answer_not_in_choices() {
	assert_lint "lint: mc answer that is not a choice" answer-not-choice alpha/x.q \
		"answer 'e' is not one of the choices"
}

test_lint_missing_miss_line() {
	assert_lint "lint: wrong choice without a miss- line" missing-miss alpha/x.q "missing miss-c"
}

test_lint_wrong_choice_count() {
	assert_lint "lint: mc with 3 choices" wrong-choice-count alpha/x.q "mc has 3 choices, want 4"
}

test_lint_duplicate_id() {
	assert_lint "lint: duplicate id across the bank" duplicate-id beta/x.q \
		"duplicate id 'x' (also in $BAD/duplicate-id/alpha/x.q)"
}

test_lint_id_not_filename() {
	assert_lint "lint: id that is not the filename" id-mismatch alpha/x.q \
		"id 'y' does not match filename 'x'"
}

test_lint_invalid_type() {
	assert_lint "lint: invalid type" bad-type alpha/x.q "invalid type 'quiz'"
}

test_lint_invalid_scope() {
	assert_lint "lint: invalid scope" bad-scope alpha/x.q "invalid scope 'core'"
}

test_lint_invalid_difficulty() {
	assert_lint "lint: invalid difficulty" bad-difficulty alpha/x.q "invalid difficulty '4'"
}

test_lint_invalid_modes() {
	assert_lint "lint: unknown mode" bad-modes alpha/x.q "invalid modes 'open,exam'"
	assert_lint "lint: duplicate mode" bad-modes-duplicate alpha/x.q "invalid modes 'open,open'"
	assert_lint "lint: empty mode in the list" bad-modes-empty alpha/x.q "invalid modes 'open,,live'"
}

test_lint_written_modes() {
	assert_lint "lint: written question not live-only" written-modes alpha/x.q \
		"written question must list modes 'live' only"
}

test_lint_task_minutes() {
	assert_lint "lint: task without minutes" task-no-minutes alpha/x.q "task has no minutes"
	assert_lint "lint: task with minutes 0" task-bad-minutes alpha/x.q "invalid minutes '0'"
}

test_lint_task_scripts() {
	assert_lint "lint: task .d without teardown.sh" task-missing-script alpha/x.q \
		"task directory is missing teardown.sh"
	assert_lint "lint: task with no .d directory" task-missing-dir alpha/x.q \
		"task directory x.d is missing"
}

test_lint_empty_links() {
	assert_lint "lint: empty links" empty-links alpha/x.q "empty links"
}

test_lint_invalid_link() {
	assert_lint "lint: link that is neither http(s) nor man name(N)" bad-link alpha/x.q \
		"invalid link 'man 7 credentials'"
}

test_lint_no_separator() {
	assert_lint "lint: no --- separator" no-separator alpha/x.q "no --- separator line"
}

# A stub stands in for curl: it logs its arguments and fails for one URL. Only
# that link may be reported; man links are never fetched; no flag, no fetch.
test_lint_links_use_curl_stub() {
	local stub=$TMP/curl-stub log=$TMP/curl.log out rc=0 calls flags
	cat >"$stub" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LINT_STUB_LOG"
for arg in "$@"; do
	[[ $arg == https://example.org/fx-t-1 ]] && exit 22
done
exit 0
STUB
	chmod +x "$stub"
	: >"$log"
	out=$(LINT_STUB_LOG=$log LINT_CURL=$stub "$LINT" "$BANK" 2>/dev/null) || rc=$?
	assert_eq "lint: without --check-links nothing is fetched" "0||0" \
		"$rc|$out|$(wc -l <"$log" | tr -d ' ')"
	rc=0
	out=$(LINT_STUB_LOG=$log LINT_CURL=$stub "$LINT" --check-links "$BANK" 2>/dev/null) || rc=$?
	assert_eq "lint --check-links reports exactly the link curl failed on" \
		"1|LINT $BANK/alpha/fx-t-1.q: unreachable link https://example.org/fx-t-1" "$rc|$out"
	calls=$(wc -l <"$log" | tr -d ' ')
	flags=$(grep -c -- '--head --silent --fail --location --max-time 10 https://' "$log" || true)
	assert_eq "lint --check-links fetches the 6 http(s) links with the right flags, not man links" \
		"6|6" "$calls|$flags"
}

# ---------------------------------------------------------------------------
# draw_questions, pkg_installed, estimate_minutes
#
# Every draw runs in a subshell that starts with set -euo pipefail, the way the
# real runner does, so a command that fails inside draw_questions aborts it
# here as it would there; nothing a test sets leaks out. The three
# functions draw_questions calls out to are stubbed inside that subshell, never
# at file scope, so the real seen_ids and missed_ids (and their tests) are
# untouched. The stubs read their data from variables the test passes:
#
#   STUB_PKGS    space-separated packages that count as installed
#   STUB_SEEN    space-separated question ids that are already in the history
#   STUB_MISSED  printf %b text of "id<TAB>count" lines
#   STUB_SEEN_RC, STUB_MISSED_RC  exit status the history stub returns (default 0)
#
# The history stubs log the directory they were given to $TMP/stub.seen.arg
# and $TMP/stub.missed.arg. draw_capture leaves the result in
# $TMP/draw.{out,err,rc}; the d_* helpers read them back.

# draw_capture [VAR=value ...] -- run draw_questions on the fixture bank with
# default settings, the given variables overriding them.
draw_capture() {
	local rc=0 assignment
	set +e
	(
		set -euo pipefail
		unset EXAM_RESULTS EXAM_TOPICS EXAM_SCOPE EXAM_DIFFICULTY EXAM_TYPES EXAM_MISSED
		unset STUB_PKGS STUB_SEEN STUB_MISSED STUB_SEEN_RC STUB_MISSED_RC
		export EXAM_BANK=$BANK EXAM_MODE=open EXAM_COUNT=25 EXAM_TASK_CAP=4 EXAM_SEED=1
		for assignment in "$@"; do
			printf -v "${assignment%%=*}" '%s' "${assignment#*=}"
			export "${assignment%%=*}"
		done
		pkg_installed() { [[ " ${STUB_PKGS-} " == *" $1 "* ]]; }
		seen_ids() {
			printf '%s\n' "$1" >"$TMP/stub.seen.arg"
			tr ' ' '\n' <<<"${STUB_SEEN-}"
			return "${STUB_SEEN_RC-0}"
		}
		missed_ids() {
			printf '%s\n' "$1" >"$TMP/stub.missed.arg"
			if [[ -n ${STUB_MISSED-} ]]; then printf '%b\n' "$STUB_MISSED"; fi
			return "${STUB_MISSED_RC-0}"
		}
		draw_questions
	) >"$TMP/draw.out" 2>"$TMP/draw.err"
	rc=$?
	set -e
	printf '%s\n' "$rc" >"$TMP/draw.rc"
}

# d_ids -- the drawn ids in draw order, space separated. d_sorted -- same, sorted.
d_ids() { sed 's|.*/||; s|\.q$||' "$TMP/draw.out" | tr '\n' ' ' | sed 's/ $//'; }
d_sorted() { sed 's|.*/||; s|\.q$||' "$TMP/draw.out" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
d_rc() { tr -d '\n' <"$TMP/draw.rc"; }
d_has_err() { grep -Fxq -- "$1" "$TMP/draw.err" && echo yes || echo no; }
d_count() { wc -l <"$TMP/draw.out" | tr -d ' '; }

test_draw_same_seed_same_draw() {
	local a b
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_SEED=7; a=$(d_ids)
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_SEED=7; b=$(d_ids)
	assert_eq "draw: the same seed draws the same questions in the same order (rc 0)" \
		"0|8|$a" "$(d_rc)|$(d_count)|$b"
}

test_draw_different_seed_differs() {
	local a b
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_SEED=1; a=$(d_ids)
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_SEED=2; b=$(d_ids)
	assert_eq "draw: seeds 1 and 2 give different orders" different \
		"$([[ -n $a && $a != "$b" ]] && echo different || echo same)"
}

test_draw_count_honoured() {
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_COUNT=3
	assert_eq "draw: --count 3 draws exactly 3 and prints no 'drew' note" \
		"0|3|0" "$(d_rc)|$(d_count)|$(grep -c '^drew ' "$TMP/draw.err" || true)"
}

test_draw_task_cap() {
	local one zero
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TASK_CAP=1
	one=$(d_count)
	assert_eq "draw: task cap 1 keeps one of the two tasks (and all 6 mc)" \
		"7|1" "$one|$(d_ids | tr ' ' '\n' | grep -c '^fx-t-' || true)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TASK_CAP=0
	zero=$(d_ids | tr ' ' '\n' | grep -c '^fx-t-' || true)
	assert_eq "draw: task cap 0 draws no tasks" "6|0" "$(d_count)|$zero"
}

test_draw_mode_filter() {
	local mode got
	for mode in open closed; do
		draw_capture STUB_PKGS=llwl-no-such-package EXAM_MODE=$mode
		got=$(d_ids | tr ' ' '\n' | grep -c '^fx-w-' || true)
		assert_eq "draw: $mode mode never returns a written question" "0|8" "$got|$(d_count)"
	done
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_MODE=live
	assert_eq "draw: live mode includes the written questions" \
		"fx-mc-1 fx-mc-2 fx-mc-3 fx-mc-4 fx-mc-5 fx-mc-6 fx-t-1 fx-t-2 fx-w-1 fx-w-2" "$(d_sorted)"
}

test_draw_filters() {
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TOPICS=beta
	assert_eq "draw: topics filter" "fx-mc-4 fx-mc-5 fx-mc-6 fx-t-2" "$(d_sorted)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TOPICS=alpha,beta EXAM_SCOPE=new
	assert_eq "draw: scope filter (and a two-topic list)" "fx-mc-2 fx-mc-4 fx-mc-6 fx-t-2" "$(d_sorted)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_DIFFICULTY=3
	assert_eq "draw: difficulty filter" "fx-mc-3 fx-mc-6 fx-t-2" "$(d_sorted)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TYPES=task
	assert_eq "draw: types filter" "fx-t-1 fx-t-2" "$(d_sorted)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_TYPES=mc,task EXAM_TOPICS=alpha EXAM_SCOPE=taught
	assert_eq "draw: filters combine (and a two-type list)" "fx-mc-1 fx-mc-3 fx-t-1" "$(d_sorted)"
}

test_draw_fewer_than_count() {
	local bad
	draw_capture EXAM_TOPICS=beta EXAM_COUNT=5
	assert_eq "draw: fewer than --count draws what exists and says 'drew 3 of 5 requested'" \
		"0|3|yes" "$(d_rc)|$(d_count)|$(d_has_err 'drew 3 of 5 requested')"
	bad=0
	while IFS= read -r line; do [[ -f $line ]] || bad=$((bad + 1)); done <"$TMP/draw.out"
	assert_eq "draw: stdout holds only .q paths, the stderr notes do not leak onto it" 0 "$bad"
}

test_draw_empty_pool_exit_2() {
	draw_capture EXAM_TOPICS=nosuchtopic
	assert_eq "draw: nothing matches -> rc 2, 'no questions match' on stderr, empty stdout" \
		"2|yes|0" "$(d_rc)|$(d_has_err 'no questions match')|$(d_count)"
}

test_draw_unavailable_task_skipped() {
	draw_capture
	assert_eq "draw: a task whose package is missing is dropped and named on stderr" \
		"fx-mc-1 fx-mc-2 fx-mc-3 fx-mc-4 fx-mc-5 fx-mc-6 fx-t-1|yes" \
		"$(d_sorted)|$(d_has_err 'skipped (needs llwl-no-such-package): fx-t-2')"
	draw_capture STUB_PKGS=llwl-no-such-package 
	assert_eq "draw: with the package installed the task is drawn and nothing is skipped" \
		"yes|no" "$([[ " $(d_ids) " == *" fx-t-2 "* ]] && echo yes || echo no)|$(d_has_err 'skipped (needs llwl-no-such-package): fx-t-2')"
}

# requires.txt: blank lines and # comments are ignored, the first MISSING
# package is the one named, and a task is available only if all are installed.
test_draw_requires_parsing() {
	local bank=$TMP/requires-bank
	cp -R "$BANK" "$bank"
	printf '# tools\n\n  pkga  \r\n# more\npkgb\n' >"$bank/beta/fx-t-2.d/requires.txt"
	draw_capture STUB_PKGS=pkga EXAM_BANK="$bank" EXAM_TYPES=task
	assert_eq "draw: requires.txt skips comments and blanks and names the first missing package" \
		"fx-t-1|yes" "$(d_sorted)|$(d_has_err 'skipped (needs pkgb): fx-t-2')"
	draw_capture STUB_PKGS="pkga pkgb" EXAM_BANK="$bank" EXAM_TYPES=task
	assert_eq "draw: every listed package installed -> the task is available" "fx-t-1 fx-t-2" "$(d_sorted)"
}

test_draw_live_unseen_first() {
	local res=$TMP/results-live open_plain open_seen
	mkdir -p "$res"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN="fx-mc-1 fx-mc-2 fx-mc-3 fx-t-1 fx-w-1" \
		EXAM_MODE=live EXAM_RESULTS="$res"
	assert_eq "draw: live mode draws the five unseen questions first" \
		"fx-mc-4 fx-mc-5 fx-mc-6 fx-t-2 fx-w-2" "$(d_ids | cut -d' ' -f1-5 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
	assert_eq "draw: live mode then fills with the five seen ones" \
		"fx-mc-1 fx-mc-2 fx-mc-3 fx-t-1 fx-w-1" "$(d_ids | cut -d' ' -f6-10 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
	assert_eq "draw: seen_ids is called with the results directory" "$res" "$(cat "$TMP/stub.seen.arg")"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN="fx-mc-1 fx-mc-2" \
		EXAM_MODE=live EXAM_RESULTS="$res" EXAM_COUNT=8
	assert_eq "draw: live mode with enough unseen questions never touches the seen ones" \
		"fx-mc-3 fx-mc-4 fx-mc-5 fx-mc-6 fx-t-1 fx-t-2 fx-w-1 fx-w-2" "$(d_sorted)"
	draw_capture STUB_PKGS=llwl-no-such-package EXAM_RESULTS="$res"
	open_plain=$(d_ids)
	draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN="fx-mc-1 fx-mc-2" EXAM_RESULTS="$res"
	open_seen=$(d_ids)
	assert_eq "draw: outside live mode history does not change the order" "$open_plain" "$open_seen"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN="fx-mc-1" EXAM_MODE=live EXAM_RESULTS="$TMP/no-such-dir"
	assert_eq "draw: a missing results directory is an empty history, not an error" \
		"0|10" "$(d_rc)|$(d_count)"
}

test_draw_missed_orders_by_count() {
	local res=$TMP/results-missed first mid last
	local missed='fx-mc-1\t1\nfx-mc-3\t3\nfx-mc-4\t1\nfx-mc-5\t2\nfx-mc-6\t2'
	mkdir -p "$res"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res"
	first=$(d_ids | cut -d' ' -f1)
	mid=$(d_ids | cut -d' ' -f2-3 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ')
	last=$(d_ids | cut -d' ' -f4-5 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ')
	assert_eq "draw --missed: most-missed first, equal counts grouped (3, then 2, then 1)" \
		"0|5|fx-mc-3|fx-mc-5 fx-mc-6 |fx-mc-1 fx-mc-4 " "$(d_rc)|$(d_count)|$first|$mid|$last"
	assert_eq "draw --missed: missed_ids is called with the results directory" "$res" "$(cat "$TMP/stub.missed.arg")"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_COUNT=2
	assert_eq "draw --missed: --count cuts from the top of the miss ranking" \
		"2|fx-mc-3" "$(d_count)|$(d_ids | cut -d' ' -f1)"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_TOPICS=beta
	assert_eq "draw --missed: the other filters still apply" "fx-mc-5 fx-mc-6 fx-mc-4" \
		"$(d_ids | sed 's/fx-mc-6 fx-mc-5/fx-mc-5 fx-mc-6/')"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_SEED=7
	first=$(d_ids)
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_SEED=7
	assert_eq "draw --missed: the same seed gives the same order, ties included" "$first" "$(d_ids)"
}

test_draw_missed_empty_history() {
	local res=$TMP/results-empty
	mkdir -p "$res"
	draw_capture EXAM_MISSED=1 EXAM_RESULTS="$res"
	assert_eq "draw --missed: no misses -> rc 2 and 'nothing missed yet'" \
		"2|yes|0" "$(d_rc)|$(d_has_err 'nothing missed yet')|$(d_count)"
	draw_capture EXAM_MISSED=1
	assert_eq "draw --missed: no results directory at all behaves the same" \
		"2|yes" "$(d_rc)|$(d_has_err 'nothing missed yet')"
}

test_draw_missed_ignores_unknown_ids() {
	local res=$TMP/results-unknown
	mkdir -p "$res"
	draw_capture STUB_MISSED='ghost-9\t5\nfx-mc-1\t1' EXAM_MISSED=1 EXAM_RESULTS="$res"
	assert_eq "draw --missed: an id that is not in the bank is never drawn" \
		"0|fx-mc-1" "$(d_rc)|$(d_ids)"
	draw_capture STUB_MISSED='ghost-9\t5' EXAM_MISSED=1 EXAM_RESULTS="$res"
	assert_eq "draw --missed: only unknown ids -> rc 2 'no missed questions match the filters'" \
		"2|yes" "$(d_rc)|$(d_has_err 'no missed questions match the filters')"
	draw_capture STUB_MISSED='fx-mc-1\t1' EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_TOPICS=beta
	assert_eq "draw --missed: misses filtered out -> the same rc 2 and message" \
		"2|yes" "$(d_rc)|$(d_has_err 'no missed questions match the filters')"
}

# A history helper that exits non-zero (a grep with no match on an empty
# history, say) must not abort the draw under errexit.
test_draw_history_helper_nonzero() {
	local res=$TMP/results-rc
	mkdir -p "$res"
	draw_capture STUB_MISSED_RC=1 EXAM_MISSED=1 EXAM_RESULTS="$res"
	assert_eq "draw --missed: missed_ids failing with no output -> rc 2 and 'nothing missed yet'" \
		"2|yes" "$(d_rc)|$(d_has_err 'nothing missed yet')"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN_RC=1 EXAM_MODE=live EXAM_RESULTS="$res"
	assert_eq "draw: seen_ids failing with no output is an empty history for a live draw" \
		"0|10" "$(d_rc)|$(d_count)"
}

test_estimate_minutes() {
	assert_eq "estimate_minutes: 1 per mc, 2 per written, a task's own minutes" \
		"16|1|0" "$(estimate_minutes "$BANK/alpha/fx-mc-1.q" "$BANK/alpha/fx-t-1.q" "$BANK/beta/fx-t-2.q" "$BANK/alpha/fx-w-1.q")|$(estimate_minutes "$BANK/beta/fx-mc-4.q")|$(estimate_minutes)"
}

test_pkg_installed_false_for_nonsense() {
	local rc=0
	pkg_installed llwl-no-such-package || rc=$?
	assert_eq "pkg_installed: false for a package that cannot exist" 1 "$rc"
}

# ---------------------------------------------------------------------------
# Results files and the report
#
# strict_run CMD ARGS... -- run a library function in a subshell with errexit,
# nounset and pipefail really on, as the runner has them, and print "END" after
# it. If the function lets a failing grep or awk abort it, END is missing.
# mk_results DIR -- start a results file in DIR (mode "open", seed 1, so the
# name is the same every time) and print its path; rows are added with
# result_append.

strict_run() {
	(
		set -euo pipefail
		"$@"
		printf 'END\n'
	)
}

mk_results() { results_path "$1" open 1; }

# report_line TSV PATTERN -- the report line that starts with PATTERN.
report_line() { report_summary "$1" "$BANK" | grep -- "^$2" || true; }

test_results_path_collision() {
	local dir=$TMP/rp-collision day p1 p2 p3
	day=$(date -u +%Y-%m-%d)
	p1=$(results_path "$dir" open 1)
	p2=$(results_path "$dir" open 1)
	p3=$(results_path "$dir" open 1)
	assert_eq "results_path: the same date, mode and seed gets -2 and -3, never the same file" \
		"$dir/$day-open-1.tsv|$dir/$day-open-1-2.tsv|$dir/$day-open-1-3.tsv" "$p1|$p2|$p3"
	assert_eq "results_path: every file exists and holds only the header row" \
		"qid"$'\t'"type"$'\t'"scope"$'\t'"result"$'\t'"confidence"$'\t'"timestamp"$'\t'"answer|1|1|1" \
		"$(head -1 "$p1")|$(wc -l <"$p1" | tr -d ' ')|$(wc -l <"$p2" | tr -d ' ')|$(wc -l <"$p3" | tr -d ' ')"
	result_append "$p1" fx-mc-1 mc taught correct 3 a
	p2=$(results_path "$dir" open 1)
	assert_eq "results_path: an existing file is never overwritten (4th call -> -4, first file keeps its row)" \
		"$dir/$day-open-1-4.tsv|2" "$p2|$(wc -l <"$p1" | tr -d ' ')"
	assert_eq "results_path: a different seed or mode is a different name, no suffix" \
		"$dir/$day-closed-9.tsv" "$(results_path "$dir" closed 9)"
}

test_results_path_creates_dir() {
	local dir=$TMP/does/not/exist/yet p
	p=$(strict_run results_path "$dir" live 5 | head -1)
	assert_eq "results_path: creates a missing results directory (and its parents)" \
		"yes|yes" "$([[ -d $dir ]] && echo yes || echo no)|$([[ -f $p ]] && echo yes || echo no)"
}

test_result_append_columns() {
	local f=$TMP/cols.tsv row cols
	: >"$f"
	result_append "$f" fx-mc-1 mc taught correct 3 b
	row=$(head -1 "$f")
	cols=$(printf '%s\n' "$row" | awk -F'\t' '{ print NF }')
	assert_eq "result_append: a row has exactly seven tab-separated columns" 7 "$cols"
	assert_eq "result_append: columns 1-5 and 7 are what was passed" \
		"fx-mc-1|mc|taught|correct|3|b" \
		"$(printf '%s\n' "$row" | awk -F'\t' '{ print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $7 }')"
	assert_eq "result_append: column 6 is a UTC ISO 8601 timestamp" yes \
		"$(printf '%s\n' "$row" | awk -F'\t' '$6 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ { print "yes"; exit } { print "no" }')"
	result_append "$f" fx-t-1 task taught unanswered - -
	result_append "$f" fx-w-1 written taught asked-discuss - -
	assert_eq "result_append: appends, one row per call; - is accepted for confidence and answer" \
		"3|fx-t-1|-|-" \
		"$(wc -l <"$f" | tr -d ' ')|$(sed -n 2p "$f" | cut -f1)|$(sed -n 2p "$f" | cut -f5)|$(sed -n 2p "$f" | cut -f7)"
}

# One valid argument list, then the same with a single field made invalid. Each
# must return 1, say something on stderr, and write nothing.
test_result_append_rejects() {
	local f=$TMP/reject.tsv rc err lines label field value idx
	local tab=$'\t' nl=$'\n' args
	: >"$f"
	for label in \
		"result|maybe" "result|CORRECT" "result|" "result|asked" \
		"confidence|4" "confidence|0" "confidence|high" "confidence|" \
		"answer|f" "answer|A" "answer|ab" "answer|" "answer|1" \
		"qid|fx${tab}mc-1" "qid|fx${nl}mc-1" "qid|" \
		"type|m${tab}c" "scope|ta${nl}ught"; do
		field=${label%%|*}
		value=${label#*|}
		case $field in
		qid) idx=0 ;;
		type) idx=1 ;;
		scope) idx=2 ;;
		result) idx=3 ;;
		confidence) idx=4 ;;
		*) idx=5 ;;
		esac
		args=(fx-mc-1 mc taught correct 3 a)
		args[idx]=$value
		rc=0
		err=$(result_append "$f" "${args[@]}" 2>&1 >/dev/null) || rc=$?
		lines=$(wc -l <"$f" | tr -d ' ')
		value=${value//$tab/<tab>}
		value=${value//$nl/<newline>}
		assert_eq "result_append: rejects $field '$value' (rc 1, message, nothing written)" \
			"1|yes|0" "$rc|$([[ -n $err ]] && echo yes || echo no)|$lines"
	done
	rc=0
	err=$(result_append "$f" fx-mc-1 mc taught 2>&1 >/dev/null) || rc=$?
	assert_eq "result_append: too few arguments -> rc 1, nothing written" \
		"1|0" "$rc|$(wc -l <"$f" | tr -d ' ')"
	for label in correct wrong unanswered skipped asked-pass asked-discuss; do
		result_append "$f" fx-mc-1 mc taught "$label" - -
	done
	for label in 1 2 3 -; do
		result_append "$f" fx-mc-1 mc taught correct "$label" -
	done
	for label in a b c d e; do
		result_append "$f" fx-mc-1 mc taught correct 2 "$label"
	done
	assert_eq "result_append: all six results, all four confidences and letters a-e are accepted" \
		15 "$(wc -l <"$f" | tr -d ' ')"
}

# Two runs and some junk in one directory.
mk_history() {
	local dir=$1 a b
	mkdir -p "$dir"
	a=$(results_path "$dir" open 1)
	result_append "$a" fx-mc-1 mc taught wrong 3 b
	result_append "$a" fx-mc-2 mc new wrong 2 c
	result_append "$a" fx-mc-3 mc taught correct 3 a
	result_append "$a" fx-t-1 task taught unanswered - -
	result_append "$a" fx-w-1 written taught asked-discuss - -
	result_append "$a" ghost-7 mc taught wrong 3 d
	b=$(results_path "$dir" closed 2)
	result_append "$b" fx-mc-1 mc taught wrong 1 c
	result_append "$b" fx-mc-2 mc new correct 3 a
	result_append "$b" fx-mc-4 mc new skipped - -
	result_append "$b" fx-mc-5 mc taught wrong 2 a
	result_append "$b" fx-mc-5 mc taught wrong 2 b
	printf 'this is not a results file\nqid fx-mc-9 wrong\n' >"$dir/junk.tsv"
	printf 'fx-mc-8\tmc\ttaught\twrong\t3\n' >"$dir/short.tsv"
	printf 'fx-mc-7\tmc\ttaught\twrong\t3\t2026-01-01T00:00:00Z\ta\n' >"$dir/notes.md"
}

test_seen_and_missed() {
	local dir=$TMP/history tab=$'\t'
	mk_history "$dir"
	assert_eq "seen_ids: every question in any results file, once each, no header, no junk" \
		"fx-mc-1 fx-mc-2 fx-mc-3 fx-mc-4 fx-mc-5 fx-t-1 fx-w-1 ghost-7" \
		"$(strict_run seen_ids "$dir" | grep -v '^END$' | tr '\n' ' ' | sed 's/ $//')"
	assert_eq "missed_ids: sorted by count descending, then id ascending (exact order)" \
		"fx-mc-1${tab}2"$'\n'"fx-mc-5${tab}2"$'\n'"fx-mc-2${tab}1"$'\n'"ghost-7${tab}1" "$(missed_ids "$dir")"
	assert_eq "missed_ids: unanswered, skipped and correct rows are not misses" \
		"" "$(missed_ids "$dir" | grep -E '^(fx-mc-3|fx-mc-4|fx-t-1|fx-w-1)' || true)"
	assert_eq "missed_ids: junk files, short rows and non-.tsv files add nothing" \
		"" "$(missed_ids "$dir" | grep -E '^(fx-mc-[789])' || true)"
}

test_history_empty_or_missing() {
	local empty=$TMP/hist-empty out
	mkdir -p "$empty"
	printf 'qid\ttype\tscope\tresult\tconfidence\ttimestamp\tanswer\n' >"$empty/header-only.tsv"
	for out in "$TMP/hist-none" "$empty"; do
		assert_eq "seen_ids: ${out##*/} gives no output and status 0 under errexit and pipefail" \
			"END" "$(strict_run seen_ids "$out")"
		assert_eq "missed_ids: ${out##*/} gives no output and status 0 under errexit and pipefail" \
			"END" "$(strict_run missed_ids "$out")"
	done
	assert_eq "seen_ids and missed_ids do not create the directory they were asked about" \
		no "$([[ -d $TMP/hist-none ]] && echo yes || echo no)"
}

test_missed_ignores_unknown_ids_in_report() {
	local f other
	f=$(mk_results "$TMP/rep-unknown")
	result_append "$f" fx-mc-1 mc taught correct 3 a
	result_append "$f" fx-mc-3 mc taught wrong 3 b
	other=$(report_summary "$f" "$BANK")
	result_append "$f" ghost-1 mc taught wrong 3 a
	result_append "$f" ghost-2 mc new wrong 3 a
	result_append "$f" ghost-3 written taught asked-discuss - -
	assert_eq "report: question ids that are not in the bank change nothing at all" \
		"$other" "$(report_summary "$f" "$BANK")"
	assert_eq "report: and the ghost ids appear nowhere in the text" \
		0 "$(report_summary "$f" "$BANK" | grep -c ghost || true)"
	assert_eq "report: a history of only unknown ids still reports, with no questions" \
		"taught: no questions|new: no questions" \
		"$(printf 'qid\ttype\tscope\tresult\tconfidence\ttimestamp\tanswer\n' >"$TMP/only-ghost.tsv"; result_append "$TMP/only-ghost.tsv" ghost-1 mc taught wrong 3 a; report_summary "$TMP/only-ghost.tsv" "$BANK" | grep -E '^(taught|new):' | tr '\n' '|' | sed 's/|$//')"
}

test_report_two_scores_independent() {
	local f before
	f=$(mk_results "$TMP/rep-two")
	result_append "$f" fx-mc-1 mc taught correct 3 a
	result_append "$f" fx-mc-3 mc taught correct 2 a
	result_append "$f" fx-mc-5 mc taught correct 3 a
	result_append "$f" fx-t-1 task taught wrong - -
	result_append "$f" fx-mc-2 mc new correct 3 a
	before=$(report_line "$f" taught)
	assert_eq "report: taught score counts mc and task rows (3 of 4 right) as N/M and a percentage" \
		"taught: 3/4 (75%)" "$before"
	assert_eq "report: new score is its own line" "new: 1/1 (100%)" "$(report_line "$f" new)"
	result_append "$f" fx-mc-4 mc new wrong 3 b
	result_append "$f" fx-t-2 task new unanswered - -
	assert_eq "report: a new-scope miss leaves the taught line exactly as it was" \
		"$before" "$(report_line "$f" taught)"
	assert_eq "report: and lowers only the new line (1 of 3)" "new: 1/3 (33%)" "$(report_line "$f" new)"
	assert_eq "report: skipped rows are left out of both totals" \
		"$before|new: 1/3 (33%)" \
		"$(result_append "$f" fx-mc-6 mc new skipped - -; result_append "$f" fx-mc-1 mc taught skipped - -; report_line "$f" taught)|$(report_line "$f" new)"
	assert_eq "report: by topic and by difficulty list N/M per group" \
		"alpha: 3/4|beta: 1/3" \
		"$(report_summary "$f" "$BANK" | sed -n '/^by topic:/,/^$/p' | grep -E '^(alpha|beta):' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: difficulty groups are numbered and sorted" \
		"1: 1/2|2: 2/3|3: 1/2" \
		"$(report_summary "$f" "$BANK" | sed -n '/^by difficulty:/,/^$/p' | grep -E '^[0-9]:' | tr '\n' '|' | sed 's/|$//')"
}

test_report_calibration() {
	local f
	f=$(mk_results "$TMP/rep-cal")
	result_append "$f" fx-mc-1 mc taught wrong 3 b
	result_append "$f" fx-mc-2 mc new wrong 3 b
	result_append "$f" fx-mc-3 mc taught wrong 2 b
	result_append "$f" fx-mc-4 mc new correct 1 a
	result_append "$f" fx-mc-5 mc taught correct 1 a
	result_append "$f" fx-mc-6 mc new correct 3 a
	result_append "$f" fx-mc-1 mc taught correct 3 a
	result_append "$f" fx-mc-2 mc new correct 2 a
	result_append "$f" fx-t-1 task taught correct - -
	result_append "$f" ghost-1 mc taught wrong 3 a
	assert_eq "report: calibration has exactly the three counts (conf 3 wrong, conf 1 right, conf 3 right)" \
		"confidently wrong: 2|lucky guesses: 2|solid: 2" \
		"$(report_summary "$f" "$BANK" | sed -n '/^calibration:/,$p' | sed 1d | grep -v '^$' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: calibration counts multiple choice only (the task row adds nothing)" \
		"confidently wrong: 0|lucky guesses: 0|solid: 0" \
		"$(f=$(mk_results "$TMP/rep-cal2"); result_append "$f" fx-t-1 task taught correct - -; report_summary "$f" "$BANK" | sed -n '/^calibration:/,$p' | sed 1d | grep -v '^$' | tr '\n' '|' | sed 's/|$//')"
}

test_report_written_unscored() {
	local f
	f=$(mk_results "$TMP/rep-written")
	result_append "$f" fx-mc-1 mc taught correct 3 a
	result_append "$f" fx-w-1 written taught asked-pass - -
	result_append "$f" fx-w-2 written new asked-discuss - -
	result_append "$f" fx-w-1 written taught asked-discuss - -
	assert_eq "report: written questions are counted on their own line" \
		"written: 3 asked, 1 passed, 2 to discuss" "$(report_line "$f" written)"
	assert_eq "report: and never touch the scores or the topic and difficulty totals" \
		"taught: 1/1 (100%)|new: no questions|alpha: 1/1|1: 1/1" \
		"$(report_summary "$f" "$BANK" | grep -E '^(taught|new|alpha|1):' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: a results file with no data rows says 'no questions' for both scores" \
		"taught: no questions|new: no questions|written: 0 asked, 0 passed, 0 to discuss" \
		"$(report_summary "$(mk_results "$TMP/rep-empty")" "$BANK" | grep -E '^(taught|new|written):' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: an empty results file reports cleanly under errexit and pipefail (ends with END)" \
		END "$(strict_run report_summary "$TMP/rep-empty"/*.tsv "$BANK" | tail -1)"
	assert_eq "report: a results file that does not exist -> rc 1 and a message" \
		"1|yes" "$(rc=0; err=$(report_summary "$TMP/no-such.tsv" "$BANK" 2>&1 >/dev/null) || rc=$?; echo "$rc|$([[ -n $err ]] && echo yes || echo no)")"
}

test_q_field_first_colon
test_q_field_crlf
test_q_field_ignores_body
test_q_choices_and_text
test_q_links_split
test_key_field_miss
test_bank_questions_sorted_ignores_d_dirs
test_lint_good_bank_clean
test_lint_missing_key
test_lint_answer_not_in_choices
test_lint_missing_miss_line
test_lint_wrong_choice_count
test_lint_duplicate_id
test_lint_id_not_filename
test_lint_invalid_type
test_lint_invalid_scope
test_lint_invalid_difficulty
test_lint_invalid_modes
test_lint_written_modes
test_lint_task_minutes
test_lint_task_scripts
test_lint_empty_links
test_lint_invalid_link
test_lint_no_separator
test_lint_links_use_curl_stub
test_draw_same_seed_same_draw
test_draw_different_seed_differs
test_draw_count_honoured
test_draw_task_cap
test_draw_mode_filter
test_draw_filters
test_draw_fewer_than_count
test_draw_empty_pool_exit_2
test_draw_unavailable_task_skipped
test_draw_requires_parsing
test_draw_live_unseen_first
test_draw_missed_orders_by_count
test_draw_missed_empty_history
test_draw_missed_ignores_unknown_ids
test_draw_history_helper_nonzero
test_estimate_minutes
test_pkg_installed_false_for_nonsense
test_results_path_collision
test_results_path_creates_dir
test_result_append_columns
test_result_append_rejects
test_seen_and_missed
test_history_empty_or_missing
test_missed_ignores_unknown_ids_in_report
test_report_two_scores_independent
test_report_calibration
test_report_written_unscored

if finish; then exit 0; else exit 1; fi
