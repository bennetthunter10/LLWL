#!/usr/bin/env bash
#
# tools/test-exam.sh -- tests for exam/lib/exam-common.sh (parser, draw, results),
# tools/lint-bank.sh and the runner exam/exam.sh.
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

test_lint_topic() {
	assert_lint "lint: topic that is not the directory name" topic-mismatch alpha/x.q \
		"topic 'gamma' does not match directory 'alpha'"
	assert_lint "lint: empty topic" topic-empty alpha/x.q "missing topic"
}

test_lint_why() {
	assert_lint "lint: mc key without why" missing-why alpha/x.q "missing why"
	assert_lint "lint: mc key with an empty why" empty-why alpha/x.q "missing why"
	assert_lint "lint: task key without why" task-missing-why alpha/x.q "missing why"
}

test_lint_written_key() {
	assert_lint "lint: written key without model" written-no-model alpha/x.q "written question has no model"
	assert_lint "lint: written key with an empty model" written-empty-model alpha/x.q \
		"written question has no model"
	assert_lint "lint: written key without follow-up" written-no-follow-up alpha/x.q \
		"written question has no follow-up"
	assert_lint "lint: written key whose follow-up has only empty items" written-empty-follow-up alpha/x.q \
		"written question has no follow-up"
}

test_lint_orphan_miss() {
	assert_lint "lint: miss- line for a letter that is not a choice" orphan-miss alpha/x.q \
		"miss-e is not a choice"
	assert_lint "lint: miss- line for the answer letter" miss-for-answer alpha/x.q \
		"miss-a is for the answer letter"
}

test_lint_empty_miss() {
	assert_lint "lint: miss- line with no text" empty-miss alpha/x.q "miss-c has no text"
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

# The draw must not depend on the awk it runs on (mawk ignores srand's seed
# value, BSD awk and gawk have their own rand() streams). These orders are
# fixed numbers: they were worked out independently with Park-Miller in
# Python, and the same text has to pass on macOS awk and on mawk.
test_draw_fixed_seed_exact_order() {
	draw_capture EXAM_SEED=1
	assert_eq "draw: seed 1 gives this exact order on every awk" \
		"fx-mc-5 fx-mc-6 fx-mc-3 fx-t-1 fx-mc-1 fx-mc-4 fx-mc-2" "$(d_ids)"
	draw_capture EXAM_SEED=2
	assert_eq "draw: seed 2 gives this exact order on every awk" \
		"fx-t-1 fx-mc-5 fx-mc-6 fx-mc-1 fx-mc-4 fx-mc-3 fx-mc-2" "$(d_ids)"
	draw_capture EXAM_SEED=42
	assert_eq "draw: seed 42 gives this exact order on every awk" \
		"fx-mc-3 fx-mc-6 fx-mc-2 fx-mc-5 fx-mc-1 fx-t-1 fx-mc-4" "$(d_ids)"
	draw_capture EXAM_SEED=0
	assert_eq "draw: seed 0 is treated as seed 1" \
		"fx-mc-5 fx-mc-6 fx-mc-3 fx-t-1 fx-mc-1 fx-mc-4 fx-mc-2" "$(d_ids)"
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
	local seed
	for seed in 1 2; do
		draw_capture STUB_PKGS=llwl-no-such-package STUB_SEEN="fx-mc-1 fx-mc-2 fx-mc-3 fx-t-1 fx-w-1" \
			EXAM_MODE=live EXAM_RESULTS="$res" EXAM_SEED=$seed
		assert_eq "draw: live mode draws the five unseen questions first (seed $seed)" \
			"fx-mc-4 fx-mc-5 fx-mc-6 fx-t-2 fx-w-2" "$(d_ids | cut -d' ' -f1-5 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
		assert_eq "draw: live mode then fills with the five seen ones (seed $seed)" \
			"fx-mc-1 fx-mc-2 fx-mc-3 fx-t-1 fx-w-1" "$(d_ids | cut -d' ' -f6-10 | tr ' ' '\n' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
	done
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
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_SEED=1
	assert_eq "draw --missed: seed 1 breaks the ties in this exact order on every awk" \
		"fx-mc-3 fx-mc-5 fx-mc-6 fx-mc-4 fx-mc-1" "$(d_ids)"
	draw_capture STUB_PKGS=llwl-no-such-package STUB_MISSED="$missed" EXAM_MISSED=1 EXAM_RESULTS="$res" EXAM_SEED=2
	assert_eq "draw --missed: seed 2 breaks the ties in this exact order on every awk" \
		"fx-mc-3 fx-mc-5 fx-mc-6 fx-mc-1 fx-mc-4" "$(d_ids)"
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
	day=$(date +%Y-%m-%d)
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

# The file name carries the local date, the one the learner sees: two zones 26
# hours apart never share a date, so a UTC name could match at most one of them.
test_results_path_local_date() {
	local a b
	a=$(TZ=Etc/GMT+12 results_path "$TMP/rp-tz-a" open 1)
	b=$(TZ=Pacific/Kiritimati results_path "$TMP/rp-tz-b" open 1)
	assert_eq "results_path: the file name has the local date" \
		"$TMP/rp-tz-a/$(TZ=Etc/GMT+12 date +%Y-%m-%d)-open-1.tsv|$TMP/rp-tz-b/$(TZ=Pacific/Kiritimati date +%Y-%m-%d)-open-1.tsv" "$a|$b"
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
	assert_eq "report: new score is its own line, labelled as where to grow next" \
		"new: 1/1 (100%) - here is where to grow next" "$(report_line "$f" new)"
	result_append "$f" fx-mc-4 mc new wrong 3 b
	result_append "$f" fx-t-2 task new unanswered - -
	assert_eq "report: a new-scope miss leaves the taught line exactly as it was" \
		"$before" "$(report_line "$f" taught)"
	assert_eq "report: and lowers only the new line (1 of 3)" "new: 1/3 (33%) - here is where to grow next" "$(report_line "$f" new)"
	assert_eq "report: skipped rows are left out of both totals" \
		"$before|new: 1/3 (33%) - here is where to grow next" \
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
	assert_eq "report: calibration is a confidence x right/wrong table for multiple choice, then the three counts (conf 3 wrong, conf 1 right, conf 3 right)" \
		"confidence   right wrong|1 (guess)        2     0|2                1     1|3 (sure)         2     2|confidently wrong: 2|lucky guesses: 2|solid: 2" \
		"$(report_summary "$f" "$BANK" | sed -n '/^calibration:/,$p' | sed 1d | grep -v '^$' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: calibration counts multiple choice only (the task row adds nothing)" \
		"confidence   right wrong|1 (guess)        0     0|2                0     0|3 (sure)         0     0|confidently wrong: 0|lucky guesses: 0|solid: 0" \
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
	assert_eq "report: written questions only: by topic and by difficulty say there is nothing scored" \
		"no scored questions|no scored questions" \
		"$(f=$(mk_results "$TMP/rep-wonly"); result_append "$f" fx-w-1 written taught asked-pass - -; report_summary "$f" "$BANK" | sed -n '/^by topic:/,/^calibration:/p' | grep -v ':$' | grep -v '^$' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: a results file with no data rows says 'no questions' for both scores" \
		"taught: no questions|new: no questions|written: 0 asked, 0 passed, 0 to discuss" \
		"$(report_summary "$(mk_results "$TMP/rep-empty")" "$BANK" | grep -E '^(taught|new|written):' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "report: an empty results file reports cleanly under errexit and pipefail (ends with END)" \
		END "$(strict_run report_summary "$TMP/rep-empty"/*.tsv "$BANK" | tail -1)"
	assert_eq "report: a results file that does not exist -> rc 1 and a message" \
		"1|yes" "$(rc=0; err=$(report_summary "$TMP/no-such.tsv" "$BANK" 2>&1 >/dev/null) || rc=$?; echo "$rc|$([[ -n $err ]] && echo yes || echo no)")"
}

# ---------------------------------------------------------------------------
# The runner, exam/exam.sh
#
# Each test runs it as a subprocess, under the same bash that runs this file
# ("$BASH"), against the fixture bank and a fresh results directory in $TMP,
# with answers piped on stdin. A stub task library (EXAM_TASK_LIB) stands in for
# the real task runtime; it logs every call to $STUB_LOG and returns the status
# in STUB_TASK_RC (default 0), so nothing here touches the machine.
#
# run_exam INPUT [VAR=value ...] [FLAGS...] -- INPUT goes through printf %b to
# stdin; leading VAR=value words become environment variables for the run. The
# output, error text and exit status land in $TMP/run.{out,err,rc}; $RES is the
# results directory (RUN_RES in the environment picks one that already exists).
# ---------------------------------------------------------------------------

EXAMSH=$HERE/../exam/exam.sh
STUB_TASK_LIB=$TMP/stub-task.sh
STUB_LOG=$TMP/stub.log
RUN_N=0
RES=

# The runner warns before the first task on anything but Ubuntu 24.04; the runs
# here read this stand-in for /etc/os-release unless a test says otherwise.
OS_2404=$TMP/os-release-2404
printf 'NAME="Ubuntu"\nID=ubuntu\nVERSION_ID="24.04"\n' >"$OS_2404"

cat >"$STUB_TASK_LIB" <<'STUB'
task_session_start() { printf 'start\n' >>"$STUB_LOG"; }
task_session_end() { printf 'end\n' >>"$STUB_LOG"; }
task_run() {
	printf 'run %s\n' "${1##*/}" >>"$STUB_LOG"
	return "${STUB_TASK_RC:-0}"
}
STUB

run_exam() {
	local input=$1 rc=0
	shift
	RUN_N=$((RUN_N + 1))
	RES=${RUN_RES:-$TMP/run-$RUN_N}
	: >"$STUB_LOG"
	(
		export EXAM_BANK=$BANK EXAM_RESULTS=$RES EXAM_UNAME=Linux EXAM_TASK_LIB=$STUB_TASK_LIB STUB_LOG EXAM_OS_RELEASE=$OS_2404
		unset EXAM_FAKE_ROOT STUB_TASK_RC
		while [[ ${1:-} == [A-Z]*=* ]]; do
			printf -v "${1%%=*}" '%s' "${1#*=}"
			export "${1%%=*}"
			shift
		done
		printf '%b' "$input" | "$BASH" "$EXAMSH" "$@"
	) >"$TMP/run.out" 2>"$TMP/run.err" || rc=$?
	printf '%s\n' "$rc" >"$TMP/run.rc"
}

r_rc() { tr -d '\n' <"$TMP/run.rc"; }
# r_has TEXT -- is the whole line TEXT in stdout? r_err_has TEXT -- in stderr?
r_has() { grep -Fxq -- "$1" "$TMP/run.out" && echo yes || echo no; }
r_err_has() { grep -Fq -- "$1" "$TMP/run.err" && echo yes || echo no; }
r_count() { grep -c -- "$1" "$TMP/run.out" || true; }
# r_tsv -- the results file this run announced in its banner.
r_tsv() { sed -n 's/^results: //p' "$TMP/run.out" | sed -n 1p; }
# r_rows [TSV] -- the data rows as "qid result confidence answer", one per line.
r_rows() {
	awk -F'\t' 'NR > 1 { print $1 " " $4 " " $5 " " $7 }' "${1:-$(r_tsv)}"
}
r_rows_joined() { r_rows | tr '\n' '|' | sed 's/|$//'; }
# r_line PATTERN -- the number of the first stdout line matching the pattern.
r_line() { grep -n -m1 -- "$1" "$TMP/run.out" | cut -d: -f1 || true; }
# r_seq -- Question headers as Q<n>, why lines as W, in the order they print.
r_seq() {
	grep -E '^(Question [0-9]+/|why: )' "$TMP/run.out" |
		sed 's/^Question \([0-9]*\)\/.*/Q\1/; s/^why: .*/W/' | tr '\n' ' ' | sed 's/ $//' || true
}

MC3=$'3\na\n3\na\n3\na\n'

test_run_open_feedback_after_each() {
	run_exam "$MC3" --topics alpha --type mc --seed 3 --mode open
	assert_eq "open: why follows every answer, before the next question" \
		"0|Q1 W Q2 W Q3 W" "$(r_rc)|$(r_seq)"
	assert_eq "open: a wrong answer shows the misconception, and the links of all three questions (5 in all)" \
		"1|5" "$(r_count '^misconception (')|$(r_count '^Learn more: ')"
}

test_run_open_feedback_content() {
	run_exam $'3\na\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "open: a wrong pick says the answer, why, the miss- line and the links" \
		"yes|yes|yes|yes" \
		"$(r_has '✘ the answer is b')|$(r_has 'why: ss -ltnp lists listening TCP sockets with their owning processes.')|$(r_has 'misconception (a): confuses disk usage with sockets')|$(r_has 'Learn more: man ss(8)')"
	run_exam $'3\nb\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "open: a right pick says correct and shows no misconception line" \
		"yes|0" "$(r_has '✔ correct')|$(r_count '^misconception')"
}

test_run_closed_no_feedback_until_end() {
	run_exam "$MC3" --topics alpha --type mc --seed 3 --mode closed
	assert_eq "closed: questions first, then the full review, a why for every question" \
		"0|Q1 Q2 Q3 W W W" "$(r_rc)|$(r_seq)"
	assert_eq "closed: no mark or link appears before the report" \
		"yes|yes" \
		"$([[ $(r_line '^score by scope:') -lt $(r_line '✔\|✘') ]] && echo yes || echo no)|$([[ $(r_line '^score by scope:') -lt $(r_line '^Learn more:') ]] && echo yes || echo no)"
	assert_eq "closed: the end review covers the right answers too (2 right, 1 wrong)" \
		"2|1|5" "$(r_count '^✔')|$(r_count '^✘')|$(r_count '^Learn more: ')"
	run_exam $'\n' --topics alpha --type task --mode closed
	assert_eq "closed: a hands-on task shows PASS only after the report" \
		"yes|1" "$([[ $(r_line '^score by scope:') -lt $(r_line '^PASS') ]] && echo yes || echo no)|$(r_count '^PASS')"
}

test_run_live_mc_no_feedback_and_replay_line() {
	run_exam $'3\na\n' --topics beta --scope taught --type mc --mode live --seed 4
	assert_eq "live: a multiple choice question gets no feedback, then the report" \
		"0|0|0|yes" "$(r_rc)|$(r_count '^why:')|$(r_count '✘')|$(r_has 'score by scope:')"
	assert_eq "live: the end names the exact replay command, and does not run it" \
		"yes|0" "$([[ $(grep -c "exam.sh review $(r_tsv)\$" "$TMP/run.out" || true) -eq 1 ]] && echo yes || echo no)|$(r_count '^you picked')"
}

test_run_live_task_pass_fail_and_pause() {
	run_exam $'\n' --topics alpha --type task --mode live
	assert_eq "live: a task shows PASS at once and asks to be talked through" \
		"yes|yes|0" "$(r_has 'PASS')|$(r_has 'Talk me through what you did - press Enter when done. ')|$(r_count '^why:')"
	run_exam $'\n' STUB_TASK_RC=1 --topics alpha --type task --mode live
	assert_eq "live: a failing task shows FAIL, and the row is wrong" \
		"yes|fx-t-1 wrong - -" "$(r_has 'FAIL')|$(r_rows_joined)"
}

test_run_live_replay_line_quoted() {
	local res="$TMP/with space/res"
	mkdir -p "$res"
	RUN_RES=$res run_exam "$MC3" --topics alpha --type mc --seed 3 --mode live
	assert_eq "live: the replay command quotes a results path with a space in it" \
		"yes" "$(r_has "To replay your misses:  $(printf '%q' "$EXAMSH") review $(printf '%q' "$(r_tsv)")")"
}

test_run_live_written_verdict() {
	run_exam $'\np\n' --topics alpha --type written --mode live
	assert_eq "live: written p -> asked-pass, confidence and answer -" \
		"0|fx-w-1 asked-pass - -" "$(r_rc)|$(r_rows_joined)"
	assert_eq "live: the prompt and the discuss prompt are shown, the model answer is not" \
		"yes|yes|0|0" \
		"$(r_has 'Explain the difference between a user and a group, in your own words.')|$(r_has 'press Enter when you have discussed it ')|$(r_count 'identity that owns files')|$(r_count 'follow-up')"
	run_exam $'\nd\n' --topics alpha --type written --mode live
	assert_eq "live: written d -> asked-discuss" "fx-w-1 asked-discuss - -" "$(r_rows_joined)"
	run_exam $'\nx\n\nzz\n' --topics alpha --type written --mode live
	assert_eq "live: three bad verdicts record asked-discuss" "fx-w-1 asked-discuss - -" "$(r_rows_joined)"
	assert_eq "live: the report counts it on the written line" \
		"yes" "$(r_has 'written: 1 asked, 0 passed, 1 to discuss')"
}

test_run_confidence_then_answer_recorded() {
	local tsv
	run_exam $'2\nc\n' --topics beta --scope taught --type mc --seed 1
	tsv=$(r_tsv)
	assert_eq "TSV: confidence asked first and written in column 5, the pick in column 7" \
		"fx-mc-5 wrong 2 c|mc|taught|7" \
		"$(r_rows_joined)|$(awk -F'\t' 'NR == 2 { print $2 }' "$tsv")|$(awk -F'\t' 'NR == 2 { print $3 }' "$tsv")|$(awk -F'\t' 'NR == 2 { print NF }' "$tsv")"
	assert_eq "the confidence prompt comes before the answer prompt" \
		"yes" "$([[ $(r_line '^confidence (1-3)? ') -le $(r_line 'answer (a-d)? ') ]] && echo yes || echo no)"
}

test_run_writes_md_summary() {
	local tsv md
	run_exam "$MC3" --topics alpha --type mc --seed 3 --mode closed
	tsv=$(r_tsv)
	md=${tsv%.tsv}.md
	assert_eq "the .md summary sits beside the TSV and names both scores" \
		"yes|yes|yes" \
		"$([[ -f $md ]] && echo yes || echo no)|$(grep -q '^taught: ' "$md" && echo yes || echo no)|$(grep -q '^new: ' "$md" && echo yes || echo no)"
	assert_eq "the .md has the heading line and lists the miss" \
		"# Exam results — closed, seed 3, $(date -u +%Y-%m-%d)|- fx-mc-2 (alpha): A config file contains the line below. Which key does the file set?" \
		"$(sed -n 1p "$md")|$(grep '^- fx-mc-2' "$md")"
}

# write_md is called directly on a hand-made TSV: a wrong, an unanswered, a right
# and an asked-discuss row, an asked-pass row, a skipped row and an id that is
# not in the bank. Only wrong/unanswered are "missed" and only asked-discuss is
# "to discuss"; ghost ids vanish from both lists.
test_md_missed_and_discuss_lists() {
	local f md
	f=$(results_path "$TMP/md-lists" open 4)
	result_append "$f" fx-mc-5 mc taught wrong 3 a
	result_append "$f" fx-mc-6 mc new unanswered - -
	result_append "$f" fx-mc-4 mc new correct 2 a
	result_append "$f" fx-t-1 task taught skipped - -
	result_append "$f" fx-w-1 written taught asked-discuss - -
	result_append "$f" fx-w-2 written new asked-pass - -
	result_append "$f" ghost-1 mc taught wrong 3 a
	result_append "$f" ghost-2 written new asked-discuss - -
	md=${f%.tsv}.md
	(
		# shellcheck source=../exam/exam.sh
		source "$EXAMSH"
		TSV=$f MODE=open SEED=4 EXAM_BANK=$BANK
		write_md
	)
	assert_eq "md: the missed list holds the wrong and unanswered rows, in file order" \
		"- fx-mc-5 (beta): Which command shows which process listens on TCP port 22?|- fx-mc-6 (beta): A client can ping an NFS server but the mount is refused. Most likely cause?" \
		"$(sed -n '/^## Questions missed/,/^## To discuss/p' "$md" | grep '^- ' | tr '\n' '|' | sed 's/|$//')"
	assert_eq "md: the to-discuss list holds only the asked-discuss row" \
		"- fx-w-1 (alpha): Explain the difference between a user and a group, in your own words." \
		"$(sed -n '/^## To discuss/,$p' "$md" | grep '^- ')"
	assert_eq "md: ids that are not in the bank appear nowhere" 0 "$(grep -c ghost "$md" || true)"
}

test_run_uppercase_answer() {
	run_exam $'  3 \n  B  \n' --topics beta --scope taught --type mc --seed 1
	assert_eq "an upper-case answer with spaces around it is accepted as b" \
		"fx-mc-5 correct 3 b" "$(r_rows_joined)"
}

test_run_bad_input_reprompts_then_unanswered() {
	run_exam $'2\nz\n\nq\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "three bad answers -> unanswered, confidence kept, answer -, two re-prompts" \
		"0|fx-mc-5 unanswered 2 -|2" "$(r_rc)|$(r_rows_joined)|$(r_count '^please enter one of')"
	run_exam $'x\n9\n\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "three bad confidences -> unanswered with confidence -, and no answer is asked" \
		"fx-mc-5 unanswered - -|0" "$(r_rows_joined)|$(r_count '^answer (')"
	run_exam $'2\nz\nb\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "a bad answer followed by a good one is just re-asked" \
		"fx-mc-5 correct 2 b" "$(r_rows_joined)"
}

test_run_eof_records_remaining_unanswered() {
	run_exam $'3\na\n' --topics alpha --type mc --seed 3
	assert_eq "EOF after one answer -> 3 rows, the other two unanswered, exit 0, .md written" \
		"0|3|2|yes" \
		"$(r_rc)|$(r_rows | wc -l | tr -d ' ')|$(r_rows | grep -c ' unanswered - -$' || true)|$([[ -f $(r_tsv | sed 's/\.tsv$/.md/') ]] && echo yes || echo no)"
	run_exam $'2\n' --topics beta --scope taught --type mc --seed 1
	assert_eq "EOF between confidence and answer -> unanswered, keeping the confidence typed" \
		"fx-mc-5 unanswered 2 -" "$(r_rows_joined)"
	run_exam "" --topics alpha --type mc,written --mode live --seed 1
	assert_eq "EOF at the first prompt in live: mc unanswered, written asked-discuss" \
		"0|3|1" \
		"$(r_rc)|$(r_rows | grep -c ' unanswered - -$' || true)|$(r_rows | grep -c '^fx-w-1 asked-discuss - -$' || true)"
}

# With nothing on stdin, a task that is reached before the first multiple choice
# prompt runs and passes (the stub needs no input); one that is not reached is
# skipped, and then no task session ever starts. Either way the log must agree
# with the row, whatever order the draw gave.
test_run_eof_task_consistent() {
	local seed ok=0 row log
	for seed in 1 2 3 4 5 6; do
		run_exam "" --topics alpha --type mc,task --seed "$seed"
		row=$(r_rows | grep '^fx-t-1 ' || true)
		log=$(tr '\n' ' ' <"$STUB_LOG" | sed 's/ $//')
		if [[ $(r_rows | grep -c ' unanswered - -$' || true) == 3 ]]; then
			if [[ $row == "fx-t-1 correct - -" && $log == "start run fx-t-1.q end" ]] ||
				[[ $row == "fx-t-1 skipped - -" && -z $log ]]; then
				ok=$((ok + 1))
			fi
		fi
	done
	assert_eq "EOF: a task row is correct with one start-run-end, or skipped with no session, for 6 seeds" 6 "$ok"
}

# sigint_run WAIT FLAGS... -- start the runner with job control on (set -m), so
# it keeps SIGINT enabled, reading a FIFO this test holds open and never writes
# to. When WAIT shows up in its output it is blocked at that prompt; it gets an
# INT. Output lands in $TMP/int.out, its exit status in $TMP/int.rc. None of
# this depends on which questions the draw picks.
sigint_run() {
	local wait_for=$1 fifo=$TMP/int.fifo
	shift
	rm -f "$fifo"
	mkfifo "$fifo"
	: >"$STUB_LOG"
	RUN_N=$((RUN_N + 1))
	RES=$TMP/run-$RUN_N
	(
		set -m
		exec 3<>"$fifo"
		env EXAM_BANK="$BANK" EXAM_RESULTS="$RES" EXAM_UNAME=Linux EXAM_TASK_LIB="$STUB_TASK_LIB" \
			STUB_LOG="$STUB_LOG" "$BASH" "$EXAMSH" "$@" <&3 >"$TMP/int.out" 2>"$TMP/int.err" &
		pid=$!
		tries=0
		while ! grep -q -- "$wait_for" "$TMP/int.out" 2>/dev/null; do
			tries=$((tries + 1))
			if ((tries > 100)) || ! kill -0 "$pid" 2>/dev/null; then break; fi
			sleep 0.1
		done
		kill -INT "$pid" 2>/dev/null || true
		rc=0
		wait "$pid" 2>/dev/null || rc=$?
		printf '%s\n' "$rc" >"$TMP/int.rc"
	) 2>/dev/null
}

int_tsv() { sed -n 's/^results: //p' "$TMP/int.out" | sed -n 1p; }

test_run_sigint_writes_partial_results_exit_130() {
	local tsv
	sigint_run 'confidence (1-3)? ' --topics alpha --type mc --seed 3
	tsv=$(int_tsv)
	assert_eq "SIGINT at the first question: exit 130, all three recorded unanswered, whole rows" \
		"130|3|3|yes" \
		"$(cat "$TMP/int.rc")|$(awk -F'\t' 'NR > 1 && $4 == "unanswered" && NF == 7 { n++ } END { print n + 0 }' "$tsv")|$(awk -F'\t' 'NR > 1 { n++ } END { print n + 0 }' "$tsv")|$([[ -f ${tsv%.tsv}.md ]] && echo yes || echo no)"
	assert_eq "SIGINT: a message says the run was interrupted" \
		1 "$(grep -c '^interrupted' "$TMP/int.out" || true)"
}

# The task has run and passed when the runner waits at the explain-it-back
# pause. The INT must keep that result and end the task session exactly once.
test_run_sigint_ends_task_session_once() {
	local tsv
	sigint_run 'Talk me through' --mode live --topics alpha --type task --seed 1
	tsv=$(int_tsv)
	assert_eq "SIGINT at the pause: exit 130, the finished task stays correct" \
		"130|fx-t-1 correct - -" \
		"$(cat "$TMP/int.rc")|$(awk -F'\t' 'NR == 2 { print $1 " " $4 " " $5 " " $7 }' "$tsv")"
	assert_eq "SIGINT: the task session started once and ended once, in that order" \
		"start|run fx-t-1.q|end|3" \
		"$(sed -n 1p "$STUB_LOG")|$(sed -n 2p "$STUB_LOG")|$(sed -n 3p "$STUB_LOG")|$(wc -l <"$STUB_LOG" | tr -d ' ')"
}

test_run_refuses_root() {
	run_exam "" EXAM_FAKE_ROOT=1 --topics alpha
	assert_eq "root: exit 1, a message about sudo, no results directory made" \
		"1|yes|no" "$(r_rc)|$(r_err_has 'not with sudo')|$([[ -d $RES ]] && echo yes || echo no)"
}

test_run_task_skipped_without_linux_or_pkg() {
	run_exam $'3\na\n3\na\n3\na\n' EXAM_UNAME=Darwin --topics alpha --seed 1
	assert_eq "not Linux: tasks are dropped with one banner note, and no task session starts" \
		"0|yes|1|0" \
		"$(r_rc)|$(r_has 'hands-on tasks need Linux, skipping them')|$(r_count '^hands-on tasks need Linux')|$(grep -c . "$STUB_LOG" || true)"
	assert_eq "not Linux: only the three multiple choice questions were drawn" \
		"yes" "$(r_has 'questions: 3')"
	run_exam "" EXAM_UNAME=Darwin --type task
	assert_eq "not Linux: asking for only tasks is a usage error" \
		"2|yes" "$(r_rc)|$(r_err_has 'need Linux')"
	run_exam "" --topics beta --seed 1
	assert_eq "a task whose package is missing is skipped with the reason named" \
		"yes|yes" "$(r_has 'questions: 3')|$(r_err_has 'skipped (needs llwl-no-such-package): fx-t-2')"
}

test_run_task_result_mapping() {
	local rc want
	for rc in 0:correct 1:wrong 3:skipped; do
		want=${rc#*:}
		run_exam $'\n' STUB_TASK_RC="${rc%%:*}" --topics alpha --type task --seed 1
		assert_eq "task_run status ${rc%%:*} is recorded as $want; one start, one end" \
			"fx-t-1 $want - -|start run fx-t-1.q end" \
			"$(r_rows_joined)|$(tr '\n' ' ' <"$STUB_LOG" | sed 's/ $//')"
	done
	run_exam $'\n' --topics alpha --type task --seed 1
	assert_eq "open: a task shows PASS, its why and its links" \
		"yes|yes|yes" \
		"$(r_has 'PASS')|$(r_has 'why: A fixture task has no answer; its check script is the answer.')|$(r_has 'Learn more: man chmod(1)')"
}

test_run_warns_on_untested_os() {
	local f=$TMP/os-release-2604
	printf 'NAME="Ubuntu"\nID=ubuntu\nVERSION_ID="26.04"\n' >"$f"
	run_exam $'\n' EXAM_OS_RELEASE="$f" --topics alpha --type task --seed 1
	assert_eq "Ubuntu 26.04: one warning, before the first task, naming 24.04 and sudo-rs" \
		"1|yes" "$(grep -c 'tested on Ubuntu 24.04' "$TMP/run.err" || true)|$(r_err_has 'sudo-rs')"
	run_exam $'\n' EXAM_OS_RELEASE="$TMP/no-such-os-release" --topics alpha --type task --seed 1
	assert_eq "no /etc/os-release: the same warning" "yes" "$(r_err_has 'tested on Ubuntu 24.04')"
	run_exam $'\n' --topics alpha --type task --seed 1
	assert_eq "Ubuntu 24.04: no warning" "no" "$(r_err_has 'tested on Ubuntu 24.04')"
	run_exam $'3\na\n3\na\n3\na\n' EXAM_OS_RELEASE="$f" --topics alpha --type mc --seed 1
	assert_eq "no hands-on task drawn: no warning" "no" "$(r_err_has 'tested on Ubuntu 24.04')"
}

test_run_task_without_runtime_stub() {
	run_exam $'\n' EXAM_TASK_LIB="$TMP/no-such-task-lib.sh" --topics alpha --type task --seed 1
	assert_eq "without a task runtime the built-in stub skips the task with a note" \
		"0|fx-t-1 skipped - -|yes" "$(r_rc)|$(r_rows_joined)|$([[ $(r_count 'not available') -ge 1 ]] && echo yes || echo no)"
}

test_run_empty_pool_exit_2() {
	run_exam "" --topics nosuchtopic
	assert_eq "empty pool: exit 2, the draw's message, no results file left behind" \
		"2|yes|0" "$(r_rc)|$(r_err_has 'no questions match')|$(find "$RES" -name '*.tsv' 2>/dev/null | wc -l | tr -d ' ')"
}

test_run_defaults_per_mode() {
	run_exam "" --mode open
	assert_eq "open banner: mode, 7 drawn, cap 4" \
		"yes|yes" "$(r_has 'mode: open')|$(r_has 'questions: 7 (up to 4 hands-on tasks)')"
	run_exam "" --mode closed
	assert_eq "closed banner: cap 3" "yes" "$(r_has 'questions: 7 (up to 3 hands-on tasks)')"
	run_exam "" --mode live
	assert_eq "live banner: cap 2, the two written questions drawn too" "yes" "$(r_has 'questions: 9 (up to 2 hands-on tasks)')"
	run_exam "" --count 2 --seed 77
	assert_eq "--count overrides the count only, the seed and a minutes estimate are in the banner" \
		"yes|yes|yes" "$(r_has 'questions: 2')|$(r_has 'seed: 77')|$([[ $(r_count '^about [0-9]* minutes$') -eq 1 ]] && echo yes || echo no)"
	run_exam "" --seed 12 --topics alpha --type mc
	assert_eq "the minutes estimate is 1 per multiple choice" "yes" "$(r_has 'about 3 minutes')"
}

test_run_default_seed_is_printed() {
	run_exam "" --topics alpha --type mc
	assert_eq "without --seed one is chosen from the clock and printed" \
		"1" "$(r_count '^seed: [1-9][0-9]*$')"
}

test_run_validation_errors() {
	local args words
	for args in "--mode exam" "--count 0" "--count abc" "--count -3" "--seed 0" "--difficulty 4" \
		"--scope core" "--type quiz" "--type mc,,task" "--bogus" "stray" "--count" "--mode"; do
		IFS=' ' read -r -a words <<<"$args"
		run_exam "" "${words[@]}"
		assert_eq "usage error: '$args' -> exit 2, a message and the --help hint, nothing run" \
			"2|yes|yes|0" "$(r_rc)|$([[ -s $TMP/run.err ]] && echo yes || echo no)|$(r_err_has -- '--help')|$(r_count '^mode:')"
	done
}

test_run_help() {
	run_exam "" --help
	assert_eq "--help: usage on stdout, exit 0" "0|1" "$(r_rc)|$(r_count '^Usage:')"
}

test_run_missed_empty_history() {
	run_exam "" --missed
	assert_eq "--missed with no history: exit 2 and 'nothing missed yet'" \
		"2|yes" "$(r_rc)|$(r_err_has 'nothing missed yet')"
}

test_run_missed_replays_history() {
	local hist=$TMP/run-hist a
	mkdir -p "$hist"
	a=$(results_path "$hist" open 1)
	result_append "$a" fx-mc-5 mc taught wrong 3 a
	result_append "$a" fx-mc-4 mc new correct 3 a
	RUN_RES=$hist run_exam $'3\nb\n' --missed --seed 5
	assert_eq "--missed draws only the missed question and records the retry as a new file" \
		"0|yes|fx-mc-5 correct 3 b" "$(r_rc)|$(r_has 'questions: 1')|$(r_rows_joined)"
}

mk_review_history() {
	local dir=$1 f
	f=$(results_path "$dir" live 9)
	result_append "$f" fx-mc-5 mc taught wrong 3 a
	result_append "$f" fx-mc-4 mc new correct 2 a
	result_append "$f" fx-mc-6 mc new unanswered - -
	result_append "$f" fx-w-1 written taught asked-discuss - -
	result_append "$f" fx-w-2 written new asked-pass - -
	result_append "$f" ghost-1 mc taught wrong 3 a
	printf '%s\n' "$f"
}

test_review_replays_misses_with_misconception() {
	local f
	f=$(mk_review_history "$TMP/rev1")
	run_exam "" review "$f"
	assert_eq "review: a wrong row shows the question, the pick, the answer, why, the miss line and links" \
		"0|yes|yes|yes|yes|yes|yes|yes" \
		"$(r_rc)|$(r_has '✘ wrong')|$(r_has 'Which command shows which process listens on TCP port 22?')|$(r_has 'you picked: a')|$(r_has 'correct answer: b')|$(r_has 'why: ss -ltnp lists listening TCP sockets with their owning processes.')|$(r_has 'misconception (a): confuses disk usage with sockets')|$(r_has 'Learn more: man ss(8)')"
	assert_eq "review: an unanswered row says the pick was nothing and has no miss line for it" \
		"yes|1" "$(r_has 'you picked: nothing')|$(r_count '^misconception')"
	assert_eq "review: right answers and passed written questions are not replayed" \
		"0|0" "$(r_count 'Which command lists the IP addresses')|$(r_count 'Walk through what happens')"
	assert_eq "review: an id that is not in the bank is skipped with a one-line note" \
		"1|0" "$(r_count 'skipping ghost-1')|$(r_count '^ghost-1')"
}

test_review_written_asked_discuss() {
	local f
	f=$(mk_review_history "$TMP/rev2")
	run_exam "" review "$f"
	assert_eq "review: an asked-discuss row shows the prompt, the model answer and each follow-up" \
		"yes|yes|yes|yes" \
		"$(r_has 'Explain the difference between a user and a group, in your own words.')|$(r_has 'model: A user is an identity that owns files and runs processes; a group is a named set of users that share access.')|$(r_has 'follow-up: What happens to a running shell when you add its user to a group?')|$(r_has 'follow-up: Can a file have more than one group?')"
}

test_review_bad_file() {
	run_exam "" review "$TMP/no-such-results.tsv"
	assert_eq "review: a missing TSV -> exit 2 and a message" "2|yes" "$(r_rc)|$([[ -s $TMP/run.err ]] && echo yes || echo no)"
	run_exam "" review
	assert_eq "review: no file named -> exit 2" "2" "$(r_rc)"
}

test_review_no_bank() {
	local f
	f=$(results_path "$TMP/rev4" open 1)
	run_exam "" EXAM_BANK="$TMP/no-such-bank" review "$f"
	assert_eq "review: a missing bank -> exit 2 and a message, not a pile of skipped ids" \
		"2|yes" "$(r_rc)|$(r_err_has 'no question bank')"
}

test_review_none_missed() {
	local f
	f=$(results_path "$TMP/rev3" open 1)
	result_append "$f" fx-mc-4 mc new correct 2 a
	run_exam "" review "$f"
	assert_eq "review: a clean run says there is nothing to replay" "0|1" "$(r_rc)|$(r_count 'nothing to replay')"
}

# ---------------------------------------------------------------------------
# The task runtime, exam/lib/task-common.sh and exam/lib/exam-task.sh
#
# Hermetic: every path lives under $TTBASE (a physical path, so a symlinked
# $TMPDIR on the Mac does not look like a symlinked parent), RUN_PRIV is empty,
# and the commands the runtime would run as root -- findmnt, systemctl, getent,
# userdel, groupdel -- are executable stubs in $TSTUB, placed first on PATH, that
# append what they were asked to $TT_LOG. The stub account and group "databases"
# are plain files in $STUB_DB.
#
# Each case runs in a child bash with errexit, nounset and pipefail really on,
# as the real scripts have them (tt_eval CODE [VAR=value ...]). Its output lands
# in $TT/stdout and $TT/stderr and its status in $TT/rc; $TT is a fresh
# directory per case holding state/ (standing in for /var/lib/llwl-exam), db/,
# bank/ and log. Seams used: EXAM_STATE_DIR, EXAM_MANIFEST, RUN_PRIV,
# EXAM_FINDMNT, EXAM_FAKE_ROOT (pretend to be root, as exam.sh does).
# ---------------------------------------------------------------------------

TASKLIB=$HERE/../exam/lib/exam-task.sh
TASKCOMMON=$HERE/../exam/lib/task-common.sh
TASKDOCKER=$HERE/../exam/lib/task-docker.sh
TTBASE=$(cd -P -- "$TMP" && pwd -P)/task
TSTUB=$TTBASE/bin
TT_N=0
TT=

mkdir -p "$TSTUB"
cat >"$TSTUB/findmnt" <<'STUB'
#!/usr/bin/env bash
printf 'findmnt %s\n' "$*" >>"$TT_LOG"
[[ -z ${STUB_FINDMNT_FAIL:-} ]] || exit 1
if [[ -f ${STUB_MOUNTS:-} ]]; then cat "$STUB_MOUNTS"; fi
exit 0
STUB
cat >"$TSTUB/systemctl" <<'STUB'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"$TT_LOG"
case $1 in
disable) exit "${STUB_DISABLE_RC:-0}" ;;
stop)
	[[ -z ${STUB_STOP_WORKS:-} ]] || : >"$STUB_DB/stopped"
	exit 0
	;;
is-active)
	[[ ! -f $STUB_DB/stopped ]] || exit 3
	exit "${STUB_ACTIVE_RC:-3}"
	;;
esac
exit 0
STUB
cat >"$TSTUB/getent" <<'STUB'
#!/usr/bin/env bash
case $1 in passwd | group) ;; *) exit 2 ;; esac
grep "^$2:" "$STUB_DB/$1" || exit 2
STUB
cat >"$TSTUB/userdel" <<'STUB'
#!/usr/bin/env bash
printf 'userdel %s\n' "$*" >>"$TT_LOG"
[[ -z ${STUB_USERDEL_FAIL:-} ]] || exit 1
for last; do :; done
{ grep -v "^$last:" "$STUB_DB/passwd" || true; } >"$STUB_DB/passwd.new"
mv "$STUB_DB/passwd.new" "$STUB_DB/passwd"
STUB
cat >"$TSTUB/groupdel" <<'STUB'
#!/usr/bin/env bash
printf 'groupdel %s\n' "$*" >>"$TT_LOG"
[[ -z ${STUB_GROUPDEL_FAIL:-} ]] || exit 1
for last; do :; done
{ grep -v "^$last:" "$STUB_DB/group" || true; } >"$STUB_DB/group.new"
mv "$STUB_DB/group.new" "$STUB_DB/group"
STUB
cat >"$TSTUB/docker" <<'STUB'
#!/usr/bin/env bash
# A stand-in for docker that answers from files in $STUB_DB and logs every call.
# Anything it does not know (prune, rmi, image rm, volume rm ...) is recorded in
# $STUB_DB/forbidden and fails, so a test can say none of that was ever asked.
printf 'docker %s\n' "$*" >>"$TT_LOG"
db=$STUB_DB
for last; do :; done
name_of() { awk -v i="$1" '$1 == i { print $2 }' "$db/$2" 2>/dev/null; }
case $1 in
info) exit "${STUB_DOCKER_INFO_RC:-0}" ;;
ps)
	[[ -z ${STUB_DOCKER_PS_FAIL:-} ]] || exit 1
	case $* in *--quiet*) cat "$db/ps.label" 2>/dev/null || true ;; *) cat "$db/ps.all" 2>/dev/null || true ;; esac
	;;
network)
	case $2 in
	ls) case $* in *--quiet*) cat "$db/net.label" 2>/dev/null || true ;; *) cat "$db/net.all" 2>/dev/null || true ;; esac ;;
	inspect)
		n=$(name_of "$last" net.all)
		[[ -n $n ]] || exit 1
		case $* in *--format*) printf '%s\n' "$n" ;; esac
		;;
	rm)
		if grep -qx "$last" "$db/net.fail" 2>/dev/null; then
			echo "Error response from daemon: network has active endpoints" >&2
			exit 1
		fi
		{ grep -v "^$last " "$db/net.all" || true; } >"$db/net.new"
		mv "$db/net.new" "$db/net.all"
		;;
	*) : >"$db/forbidden"; exit 99 ;;
	esac
	;;
container)
	case $2 in
	inspect)
		n=$(name_of "$last" ps.all)
		[[ -n $n ]] || exit 1
		case $* in *--format*) printf '/%s\n' "$n" ;; esac
		;;
	*) : >"$db/forbidden"; exit 99 ;;
	esac
	;;
rm)
	if grep -qx "$last" "$db/rm.fail" 2>/dev/null; then
		echo "Error: cannot remove" >&2
		exit 1
	fi
	{ grep -v "^$last " "$db/ps.all" || true; } >"$db/ps.new"
	mv "$db/ps.new" "$db/ps.all"
	;;
image)
	case $2 in
	inspect) grep -qx -- "$last" "$db/images.present" 2>/dev/null || exit 1 ;;
	*) : >"$db/forbidden"; exit 99 ;;
	esac
	;;
images)
	case $* in
	*dangling=true*) cat "$db/img.dangling" 2>/dev/null || true ;;
	*) cat "$db/img.tagged" 2>/dev/null || true ;;
	esac
	;;
*) : >"$db/forbidden"; exit 99 ;;
esac
STUB
cat >"$TSTUB/timeout" <<'STUB'
#!/usr/bin/env bash
# A stand-in for timeout: log it, drop its options and the limit, run the rest.
printf 'timeout %s\n' "$*" >>"$TT_LOG"
while [[ $1 == --* ]]; do shift; done
shift
exec "$@"
STUB
# A stand-in for sudo: log what it was asked to run, then run it.
cat >"$TSTUB/fakepriv" <<'STUB'
#!/usr/bin/env bash
printf 'priv %s\n' "$*" >>"$TT_LOG"
exec "$@"
STUB
chmod +x "$TSTUB"/*

tt_new() {
	TT_N=$((TT_N + 1))
	TT=$TTBASE/t$TT_N
	rm -rf "$TT"
	mkdir -p "$TT/llwl-exam-state" "$TT/db" "$TT/bank"
	: >"$TT/log"
	: >"$TT/db/passwd"
	: >"$TT/db/group"
	: >"$TT/in"
}

tt_eval() {
	local code=$1 rc=0
	local -a extra=()
	shift
	while [[ $# -gt 0 ]]; do
		extra[${#extra[@]}]=$1
		shift
	done
	env -u EXAM_TASK_ID -u EXAM_TASK_QUIET -u EXAM_FAKE_ROOT -u EXAM_FINDMNT \
		PATH="$TSTUB:$PATH" TT_LOG="$TT/log" STUB_DB="$TT/db" TASK_COMMON="$TASKCOMMON" TT_B="$TT/bank" \
		EXAM_STATE_DIR="$TT/llwl-exam-state" EXAM_MANIFEST="$TT/llwl-exam-state/session.manifest" RUN_PRIV= \
		${extra[@]+"${extra[@]}"} \
		"$BASH" -c $'set -euo pipefail; source "$1"; source "$2"; eval "$3"' _ "$HERE/../exam/lib/exam-common.sh" "$TASKLIB" "$code" \
		<"$TT/in" >"$TT/stdout" 2>"$TT/stderr" || rc=$?
	printf '%s\n' "$rc" >"$TT/rc"
}

tt_rc() { tr -d '\n' <"$TT/rc"; }
tt_out() { cat "$TT/stdout"; }
tt_has() { grep -Fq -- "$1" "$TT/stdout" && echo yes || echo no; }
tt_err_has() { grep -Fq -- "$1" "$TT/stderr" && echo yes || echo no; }
tt_exists() { if [[ -e $1 || -L $1 ]]; then echo yes; else echo no; fi; }
# The log, or the manifest, as one line with | between lines.
tt_log() { { grep -v '^findmnt' "$TT/log" || true; } | tr '\n' '|' | sed 's/|$//'; }
tt_mf() {
	if [[ -f $TT/llwl-exam-state/session.manifest ]]; then
		tr '\n' '|' <"$TT/llwl-exam-state/session.manifest" | sed 's/|$//'
	else
		printf 'MISSING'
	fi
}
tt_write_mf() {
	mkdir -p "$TT/llwl-exam-state"
	printf '%s\n' "$@" >"$TT/llwl-exam-state/session.manifest"
}
tt_allowed() {
	local p=$1
	shift
	tt_eval $'if task_path_allowed "$T_P"; then echo yes; else echo no; fi' T_P="$p" "$@"
	tt_out
}
# tt_teardown ID [VAR=value ...] -- run task_teardown_standard as task ID.
tt_teardown() {
	local id=$1
	shift
	tt_eval 'task_teardown_standard' EXAM_TASK_ID="$id" "$@"
}

test_path_allowed_inside_and_prefix() {
	local s p ok=""
	tt_new
	s=$TT/llwl-exam-state
	for p in "$s/a" "$s/a/b/c" "$s/a/" "$s/with space" "/etc/llwl-exam-thing" "/srv/llwl-exam-x/" "$TT/llwl-exam-here"; do
		ok="$ok$(tt_allowed "$p") "
	done
	assert_eq "task_path_allowed: inside the state dir, trailing slash ignored, or a final component llwl-exam-*" \
		"yes yes yes yes yes yes yes " "$ok"
	assert_eq "task_path_allowed: a path under llwl-exam-test.* is not allowed by its ancestors' names" \
		"no" "$(tt_allowed "$TT/other/thing")"
}

test_path_allowed_rejects_dotdot_and_outside() {
	local s p got want
	tt_new
	s=$TT/llwl-exam-state
	got=""
	for p in /etc/passwd "$s/../x" "$s/a/.." "$s/./x" "$s//x" "$s" "$s/" "relative/llwl-exam-x" "" / \
		"${s}-sibling/x" /etc/llwl-exam /llwl-exam-x/.. "$s/a\\b" "$s/a"$'\t'"b" /var/lib/llwl-examx/y; do
		got="$got$(tt_allowed "$p") "
	done
	want="no no no no no no no no no no no no no no no no "
	assert_eq "task_path_allowed: refuses outside paths, dotdot, empty and dot segments, the state root, relative, '/', lookalikes" \
		"$want" "$got"
}

test_manifest_add_lines_and_rejects() {
	local m
	tt_new
	m=$TT/llwl-exam-state/session.manifest
	tt_eval $'EXAM_TASK_ID=t1 task_manifest_add path "$T_V"' T_V='/x/llwl-exam-a b'
	assert_eq "task_manifest_add: one '<id> <kind> <value>' line, a value with spaces kept whole" \
		"0|t1 path /x/llwl-exam-a b" "$(tt_rc)|$(cat "$m")"
	assert_eq "task_manifest_add: the manifest is private (mode 600)" \
		"1" "$(find "$m" -maxdepth 0 -perm 600 | wc -l | tr -d ' ')"
	tt_eval 'task_manifest_add note hello'
	assert_eq "task_manifest_add: without EXAM_TASK_ID the owner is 'standalone'" \
		"standalone note hello" "$(tail -1 "$m")"
	tt_eval 'task_manifest_add image busybox'
	assert_eq "task_manifest_add: an unknown kind (images are never recorded) is refused with a message" \
		"1|yes|2" "$(tt_rc)|$(tt_err_has "unknown kind 'image'")|$(wc -l <"$m" | tr -d ' ')"
	tt_eval $'task_manifest_add path "$T_V"' T_V=$'/x/llwl-exam-a\nt1 user root'
	assert_eq "task_manifest_add: a value with a newline is refused and nothing is written" \
		"1|2" "$(tt_rc)|$(wc -l <"$m" | tr -d ' ')"
	tt_eval 'task_manifest_add path ""'
	assert_eq "task_manifest_add: an empty value is refused" "1|2" "$(tt_rc)|$(wc -l <"$m" | tr -d ' ')"
	tt_eval 'EXAM_TASK_ID="a b" task_manifest_add path /x/llwl-exam-a'
	assert_eq "task_manifest_add: a task id with a space is refused" "1|2" "$(tt_rc)|$(wc -l <"$m" | tr -d ' ')"
	tt_eval 'unset EXAM_MANIFEST; task_manifest_add note hi'
	assert_eq "task_manifest_add: the default manifest is standalone.manifest in the state dir" \
		"0|standalone note hi" "$(tt_rc)|$(cat "$TT/llwl-exam-state/standalone.manifest")"
}

test_teardown_standard_removes_allowed_entries() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/t1/deep" "$s/home-u1"
	: >"$s/t1/deep/file"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/home-u1" >"$TT/db/passwd"
	printf 'llwl-exam-g1:x:900:\n' >"$TT/db/group"
	tt_write_mf "t1 path $s/t1" "t1 note anything at all" "t1 user llwl-exam-u1" \
		"t1 group llwl-exam-g1" "t1 unit llwl-exam-a.service"
	tt_teardown t1
	assert_eq "teardown: reverse order (unit, group, user), the unit reset, one daemon-reload at the end, a note is not acted on" \
		"systemctl disable --now -- llwl-exam-a.service|systemctl reset-failed -- llwl-exam-a.service|groupdel -- llwl-exam-g1|userdel --remove -- llwl-exam-u1|systemctl daemon-reload" \
		"$(tt_log)"
	assert_eq "teardown: returns 0, removes the path, and the emptied manifest goes with it" \
		"0|no|MISSING" "$(tt_rc)|$(tt_exists "$s/t1")|$(tt_mf)"
	assert_eq "teardown: the state dir stays because something else is in it (rmdir, never rm -rf)" \
		"yes" "$(tt_exists "$s/home-u1")"
}

test_teardown_standard_refuses_tampered_manifest() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/keep" "$TT/x"
	printf 'root:x:0:0::/root:/bin/bash\n' >"$TT/db/passwd"
	printf 'docker:x:999:\n' >"$TT/db/group"
	tt_write_mf "t1 user root" "t1 unit ssh.service" "t1 group docker" "t1 path /etc/passwd" \
		"t1 path $s/../x" "t1 path $s" "t1 path $s/keep" \
		"t1 user llwl-exam-" "t1 user llwl-exam-Bob" "t1 unit llwl-exam-a.txt" \
		"t1 unit llwl-exam-a.service;reboot" "t1 group llwl-exam-a b" "t1 path /tmp/notmine" "t1 wibble x"
	tt_teardown t1
	assert_eq "tampered: non-zero return, and the legitimate path in the same manifest was removed" \
		"1|no" "$(tt_rc)|$(tt_exists "$s/keep")"
	assert_eq "tampered: every refused line is still in the manifest, in order, the legitimate one is gone" \
		"t1 user root|t1 unit ssh.service|t1 group docker|t1 path /etc/passwd|t1 path $s/../x|t1 path $s|t1 user llwl-exam-|t1 user llwl-exam-Bob|t1 unit llwl-exam-a.txt|t1 unit llwl-exam-a.service;reboot|t1 group llwl-exam-a b|t1 path /tmp/notmine|t1 wibble x" \
		"$(tt_mf)"
	assert_eq "tampered: nothing was disabled, no account or group was touched, root and docker are still listed" \
		"|root:x:0:0::/root:/bin/bash|docker:x:999:" "$(tt_log)|$(cat "$TT/db/passwd")|$(cat "$TT/db/group")"
	assert_eq "tampered: the dotdot target, the state dir and /etc/passwd all survive; each refusal is named" \
		"yes|yes|yes|yes|yes|yes" \
		"$(tt_exists "$TT/x")|$(tt_exists "$s")|$(tt_err_has 'refusing to remove user root')|$(tt_err_has 'refusing to remove unit ssh.service')|$(tt_err_has 'refusing to remove group docker')|$(tt_err_has 'refusing to remove path /etc/passwd')"
}

test_teardown_standard_leaves_other_tasks_alone() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/a" "$s/b"
	printf 'llwl-exam-u2:x:901:901::/nonexistent:/bin/sh\n' >"$TT/db/passwd"
	tt_write_mf "t2 path $s/b" "t1 path $s/a" "t2 user llwl-exam-u2" "t10 path $s/b"
	tt_teardown t1
	assert_eq "other tasks: only t1's path went; t2's and t10's entries, path and account are untouched" \
		"0|no|yes|t2 path $s/b|t2 user llwl-exam-u2|t10 path $s/b|1|" \
		"$(tt_rc)|$(tt_exists "$s/a")|$(tt_exists "$s/b")|$(tt_mf)|$(wc -l <"$TT/db/passwd" | tr -d ' ')|$(tt_log)"
}

# The manifest is rewritten into a new file that is renamed over the old one, so
# a kill half way leaves either the old manifest or the new one, never a
# truncated one. A read-only manifest file in a writable directory shows it: the
# rename works where truncating in place could not, and the inode changes.
test_teardown_standard_rewrites_manifest_atomically() {
	local s m
	tt_new
	s=$TT/llwl-exam-state
	m=$s/session.manifest
	mkdir -p "$s/a"
	tt_write_mf "t2 note keep" "t1 path $s/a" "t3 note also"
	chmod 400 "$m"
	# A second name for the old file: after a rename it is no longer the manifest.
	ln "$m" "$TT/old-manifest"
	tt_teardown t1
	assert_eq "rewrite: rc 0, only t1's line went, the others kept in order" \
		"0|no|t2 note keep|t3 note also" "$(tt_rc)|$(tt_exists "$s/a")|$(tt_mf)"
	assert_eq "rewrite: a new file (inode changed), mode 600, no temporary file left beside it" \
		"yes|1|0" \
		"$([[ ! $m -ef $TT/old-manifest ]] && echo yes || echo no)|$(find "$m" -maxdepth 0 -perm 600 | wc -l | tr -d ' ')|$(find "$s" -name '*.new.*' | wc -l | tr -d ' ')"
}

test_teardown_standard_never_deletes_through_a_mount() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/m1/sub" "$s/m1-other"
	: >"$s/m1/sub/precious"
	printf '%s\n' "$s/m1/sub" >"$TT/mounts"
	tt_write_mf "t1 path $s/m1"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "mount below: refused, rc 1, the directory and its contents are left, the line stays" \
		"1|yes|yes|no|t1 path $s/m1" \
		"$(tt_rc)|$(tt_exists "$s/m1/sub/precious")|$(tt_err_has 'mounted at or below')|$(tt_has 'removing')|$(tt_mf)"
	printf '%s\n' "$s/m1" >"$TT/mounts"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "mount at the path itself: refused too" "1|yes" "$(tt_rc)|$(tt_exists "$s/m1/sub/precious")"
	printf '%s\n' "$s/m1-other" "/mnt/elsewhere" "/" >"$TT/mounts"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "unrelated mounts (a sibling with the same prefix, other places, /) do not block removal" \
		"0|no|MISSING" "$(tt_rc)|$(tt_exists "$s/m1")|$(tt_mf)"
	mkdir -p "$s/sp ace/sub"
	printf '%s\n' "$s/sp\\x20ace/sub" >"$TT/mounts"
	tt_write_mf "t1 path $s/sp ace"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "a mount under a path with a space (findmnt writes \\x20) is found" \
		"1|yes" "$(tt_rc)|$(tt_exists "$s/sp ace/sub")"
}

test_teardown_standard_findmnt_unavailable_refuses() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/m1"
	tt_write_mf "t1 path $s/m1"
	tt_teardown t1 EXAM_FINDMNT=llwl-no-such-findmnt
	assert_eq "findmnt missing: the deletion is refused, with a warning, and the path stays" \
		"1|yes|yes|t1 path $s/m1" "$(tt_rc)|$(tt_exists "$s/m1")|$(tt_err_has 'cannot tell whether anything is mounted')|$(tt_mf)"
	tt_teardown t1 STUB_FINDMNT_FAIL=1
	assert_eq "findmnt failing: refused as well" "1|yes" "$(tt_rc)|$(tt_exists "$s/m1")"
}

test_teardown_standard_symlinks() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$TT/outside" "$TT/outside2" "$TT/real"
	: >"$TT/outside/keep.txt"
	: >"$TT/outside2/victim"
	ln -s "$TT/outside" "$s/lnk1"
	ln -s "$TT/outside" "$s/lnk2"
	tt_write_mf "t1 path $s/lnk1" "t1 path $s/lnk2/"
	tt_teardown t1
	assert_eq "symlink entries: the links are removed as links; what they pointed at is untouched" \
		"0|no|no|yes" "$(tt_rc)|$(tt_exists "$s/lnk1")|$(tt_exists "$s/lnk2")|$(tt_exists "$TT/outside/keep.txt")"
	mkdir -p "$s"
	ln -s "$TT/outside2" "$s/dirlink"
	tt_write_mf "t1 path $s/dirlink/victim"
	tt_teardown t1
	assert_eq "a path reached through a symlinked parent that leaves the state dir is refused" \
		"1|yes|yes" "$(tt_rc)|$(tt_exists "$TT/outside2/victim")|$(tt_err_has 'reached through a symlink')"
	ln -s "$TT/real" "$TT/lp"
	mkdir -p "$TT/real/llwl-exam-x"
	tt_write_mf "t1 path $TT/lp/llwl-exam-x"
	tt_teardown t1
	assert_eq "same for an llwl-exam-* path whose parent is a symlink" \
		"1|yes" "$(tt_rc)|$(tt_exists "$TT/real/llwl-exam-x")"
}

test_teardown_standard_tolerates_what_is_gone() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	tt_write_mf "t1 path $s/never-made" "t1 unit llwl-exam-gone.service" "t1 user llwl-exam-gone" "t1 group llwl-exam-gone"
	tt_teardown t1 STUB_DISABLE_RC=1
	assert_eq "gone paths, a unit that does not exist, a missing account and group: rc 0 and the lines go" \
		"0|MISSING|no" "$(tt_rc)|$(tt_mf)|$(tt_has refusing)"
	tt_write_mf "t1 unit llwl-exam-stuck.service"
	tt_teardown t1 STUB_DISABLE_RC=1 STUB_ACTIVE_RC=0
	assert_eq "a unit that will not stop is a failure: rc 1, the line stays" \
		"1|t1 unit llwl-exam-stuck.service|yes" "$(tt_rc)|$(tt_mf)|$(tt_err_has 'could not remove unit')"
	printf 'llwl-exam-u1:x:900:900::/nonexistent:/bin/sh\n' >"$TT/db/passwd"
	printf 'llwl-exam-g1:x:900:\n' >"$TT/db/group"
	tt_write_mf "t1 user llwl-exam-u1" "t1 group llwl-exam-g1"
	tt_teardown t1 STUB_USERDEL_FAIL=1 STUB_GROUPDEL_FAIL=1
	assert_eq "userdel and groupdel failing: rc 1, both lines stay, both reported" \
		"1|t1 user llwl-exam-u1|t1 group llwl-exam-g1|yes|yes" \
		"$(tt_rc)|$(tt_mf | cut -d'|' -f1)|$(tt_mf | cut -d'|' -f2)|$(tt_err_has 'could not remove user')|$(tt_err_has 'could not remove group')"
}

test_teardown_standard_user_home_gate() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/h"
	printf 'llwl-exam-u1:x:900:900::/etc:/bin/sh\n' >"$TT/db/passwd"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1
	assert_eq "an account whose home is /etc: deleted WITHOUT --remove, with a warning" \
		"0|userdel -- llwl-exam-u1|yes" "$(tt_rc)|$(tt_log)|$(tt_err_has 'keeping the home directory /etc')"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/h" >"$TT/db/passwd"
	printf '%s\n' "$s/h/sub" >"$TT/mounts"
	: >"$TT/log"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "a home with a mount inside it: the account goes, --remove is not used" \
		"userdel -- llwl-exam-u1" "$(tt_log)"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/h" >"$TT/db/passwd"
	: >"$TT/log"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1
	assert_eq "a home inside the state dir with nothing mounted: --remove" \
		"userdel --remove -- llwl-exam-u1" "$(tt_log)"
}

# The home directory goes through the same gates as a path entry: cleaned of
# trailing slashes, not a symlink, parent resolves to itself, nothing mounted at
# or below it. Any failure keeps the home (the account goes without --remove).
test_teardown_standard_user_home_gate_symlinks_and_slashes() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$TT/outside/h" "$s/real"
	ln -s "$TT/outside/h" "$s/hl"
	tt_write_mf "t1 user llwl-exam-u1"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/hl" >"$TT/db/passwd"
	tt_teardown t1
	assert_eq "home is a symlink: the account goes, --remove is not used" \
		"userdel -- llwl-exam-u1" "$(tt_log)"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/hl/" >"$TT/db/passwd"
	: >"$TT/log"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1
	assert_eq "home is a symlink written with a trailing slash: still not removed" \
		"userdel -- llwl-exam-u1" "$(tt_log)"
	mkdir -p "$s/h/sub"
	printf '%s\n' "$s/h/sub" >"$TT/mounts"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/h/" >"$TT/db/passwd"
	: >"$TT/log"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1 STUB_MOUNTS="$TT/mounts"
	assert_eq "home with a trailing slash and a mount beneath it: --remove is not used" \
		"userdel -- llwl-exam-u1" "$(tt_log)"
	ln -s "$TT/outside" "$s/dirlink"
	printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$s/dirlink/h" >"$TT/db/passwd"
	: >"$TT/log"
	tt_write_mf "t1 user llwl-exam-u1"
	tt_teardown t1
	assert_eq "home behind a symlinked parent that leaves the state dir: --remove is not used" \
		"userdel -- llwl-exam-u1|yes" "$(tt_log)|$(tt_exists "$TT/outside/h")"
}

# The manifest is root's file: when it is not ours, or anyone else can write to
# it, it is not believed. EXAM_FAKE_EUID stands in for the effective uid, so
# "running as root" can be tested by an ordinary user: the manifest below is
# owned by the test user, so to a pretend root it belongs to someone else.
test_manifest_ownership_and_mode_checked() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/a"
	tt_write_mf "t1 path $s/a"
	chmod 600 "$s/session.manifest"
	tt_teardown t1 EXAM_FAKE_EUID=0
	assert_eq "as root, a manifest owned by someone else: refused, rc 1, nothing acted on, manifest unchanged" \
		"1|yes|yes|t1 path $s/a" \
		"$(tt_rc)|$(tt_exists "$s/a")|$(tt_err_has 'not owned by')|$(tt_mf)"
	mkdir -p "$s/a"
	tt_write_mf "t1 path $s/a"
	chmod 660 "$s/session.manifest"
	tt_teardown t1
	assert_eq "a group-writable manifest: refused, nothing acted on" \
		"1|yes|yes" "$(tt_rc)|$(tt_exists "$s/a")|$(tt_err_has 'writable by')"
	tt_write_mf "t1 path $s/a"
	chmod 602 "$s/session.manifest"
	tt_teardown t1
	assert_eq "an other-writable manifest: refused" "1|yes" "$(tt_rc)|$(tt_exists "$s/a")"
	tt_write_mf "t1 path $s/a"
	chmod 600 "$s/session.manifest"
	tt_teardown t1
	assert_eq "our own mode-600 manifest is processed" "0|no" "$(tt_rc)|$(tt_exists "$s/a")"
	tt_write_mf "t1 note x"
	chmod 600 "$s/session.manifest"
	tt_eval $'task_manifest_add note y' EXAM_FAKE_EUID=0
	assert_eq "task_manifest_add: will not append to a manifest it does not own" \
		"1|t1 note x" "$(tt_rc)|$(tt_mf)"
	rm "$s/session.manifest"
	: >"$TT/real.manifest"
	ln -s "$TT/real.manifest" "$s/session.manifest"
	tt_eval $'task_manifest_add note y'
	assert_eq "task_manifest_add: will not write through a symlinked manifest" \
		"1|0" "$(tt_rc)|$(wc -c <"$TT/real.manifest" | tr -d ' ')"
}

test_session_start_refuses_untrusted_existing_manifest() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	tt_eval $'mkdir -p "$EXAM_STATE_DIR"; ln -s "$TT_LOG" "$EXAM_STATE_DIR/session-$$.manifest"; rc=0; task_session_start || rc=$?; echo "rc=$rc"'
	assert_eq "session start: a pre-existing symlink as the session manifest is refused, and left alone" \
		"rc=1|yes|yes" "$(grep '^rc=' "$TT/stdout")|$(tt_err_has 'not trusted')|$([[ -L $(ls "$s"/session-*.manifest) ]] && echo yes || echo no)"
	tt_new
	s=$TT/llwl-exam-state
	tt_eval $'mkdir -p "$EXAM_STATE_DIR"; : >"$EXAM_STATE_DIR/session-$$.manifest"; rc=0; task_session_start || rc=$?; echo "rc=$rc"' EXAM_FAKE_EUID=0
	assert_eq "session start: a pre-existing manifest owned by someone else is refused" \
		"rc=1|yes" "$(grep '^rc=' "$TT/stdout")|$(tt_err_has 'not trusted')"
}

# findmnt --raw writes every byte >= 0x7f as \xNN, so a mount under a path with
# such a byte in it could not be matched. Paths must be printable ASCII, under
# any locale. The raw 0xff path cannot exist on the Mac (APFS wants UTF-8
# names), so its teardown case checks only that the line is refused and kept.
test_non_ascii_paths_refused() {
	local s loc locs="C" p
	tt_new
	s=$TT/llwl-exam-state
	# One UTF-8 locale if the machine has one; the C locale is always run.
	loc=$(locale -a 2>/dev/null | grep -i 'utf-\{0,1\}8' | head -1 || true)
	if [[ -n $loc ]]; then locs="C $loc"; fi
	mkdir -p "$TTBASE/bin-rm"
	cat >"$TTBASE/bin-rm/rm" <<'STUB'
#!/usr/bin/env bash
printf 'rm %s\n' "$*" >>"$TT_LOG"
exec /bin/rm "$@"
STUB
	chmod +x "$TTBASE/bin-rm/rm"
	for loc in $locs; do
		tt_new
		s=$TT/llwl-exam-state
		assert_eq "[$loc] task_path_allowed: a UTF-8 é, a raw 0xff byte, DEL, and the llwl-exam- prefix route are all refused; plain ASCII still passes" \
			"no no no no yes yes" \
			"$(tt_allowed "$s/café" LC_ALL="$loc") $(tt_allowed "$s/caf"$'\xff' LC_ALL="$loc") $(tt_allowed "$s/a"$'\x7f' LC_ALL="$loc") $(tt_allowed "/srv/llwl-exam-café" LC_ALL="$loc") $(tt_allowed "$s/with space" LC_ALL="$loc") $(tt_allowed "$s/a~z" LC_ALL="$loc")"
		mkdir -p "$s/café/sub"
		printf '%s\n' "$s/caf\\xc3\\xa9/sub" >"$TT/mounts"
		tt_write_mf "t1 path $s/café" "t1 path $s/caf"$'\xff'
		tt_teardown t1 LC_ALL="$loc" STUB_MOUNTS="$TT/mounts" PATH="$TTBASE/bin-rm:$TSTUB:$PATH"
		assert_eq "[$loc] a path entry with non-ASCII bytes: refused, rc 1, directory left, no rm, both lines kept" \
			"1|yes|0|2" \
			"$(tt_rc)|$(tt_exists "$s/café/sub")|$(grep -c '^rm .*caf' "$TT/log" || true)|$(wc -l <"$s/session.manifest" | tr -d ' ')"
		for p in "$s/café" "$s/café/"; do
			printf 'llwl-exam-u1:x:900:900::%s:/bin/sh\n' "$p" >"$TT/db/passwd"
			: >"$TT/log"
			tt_write_mf "t1 user llwl-exam-u1"
			tt_teardown t1 LC_ALL="$loc"
			assert_eq "[$loc] a home with non-ASCII bytes ($p): the account goes, --remove is not used" \
				"userdel -- llwl-exam-u1" "$(tt_log)"
		done
	done
}

test_teardown_standard_cleans_up_when_empty() {
	local s
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/a"
	tt_write_mf "t1 path $s/a"
	tt_teardown t1
	assert_eq "nothing left: the manifest and then the (empty) state dir are removed" \
		"0|MISSING|no" "$(tt_rc)|$(tt_mf)|$(tt_exists "$s")"
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/a"
	: >"$s/stray"
	tt_write_mf "t1 path $s/a"
	tt_teardown t1
	assert_eq "a state dir with something else in it is left alone, never rm -rf'd" \
		"0|MISSING|yes" "$(tt_rc)|$(tt_mf)|$(tt_exists "$s/stray")"
	tt_new
	s=$TT/llwl-exam-state
	mkdir -p "$s/a"
	tt_write_mf "t1 path $s/a" "t2 note later"
	tt_teardown t1
	assert_eq "another task's line keeps the manifest" "t2 note later" "$(tt_mf)"
	tt_new
	tt_teardown t1
	assert_eq "no manifest at all: rc 0, and the empty state dir is removed" \
		"0|no" "$(tt_rc)|$(tt_exists "$TT/llwl-exam-state")"
}

test_manifest_has_and_claim() {
	local m
	tt_new
	m=$TT/llwl-exam-state/session.manifest
	tt_write_mf "t1 path /x/llwl-exam-a" "t2 path /x/llwl-exam-b" "t1 user llwl-exam-u" "standalone note n"
	tt_eval $'for v in /x/llwl-exam-a /x/llwl-exam-b /x/llwl-exam-a/sub "/x/llwl-exam-."; do
	if task_manifest_has path "$v"; then printf yes; else printf no; fi
	printf " "
done' EXAM_TASK_ID=t1
	assert_eq "task_manifest_has: this task's exact line only (not another task's, a longer value, or a regex match)" \
		"yes no no no " "$(tt_out)"
	tt_eval $'if task_manifest_has user llwl-exam-u; then echo yes; else echo no; fi' EXAM_TASK_ID=t1
	assert_eq "task_manifest_has: the kind is part of the match" "yes" "$(tt_out)"
	tt_eval $'if task_manifest_has path /x/llwl-exam-a; then echo yes; else echo no; fi' EXAM_TASK_ID=t
	assert_eq "task_manifest_has: an id that is only a prefix of the owner does not match" "no" "$(tt_out)"
	tt_eval $'if task_manifest_has note n; then echo yes; else echo no; fi'
	assert_eq "task_manifest_has: without EXAM_TASK_ID the owner is 'standalone'" "yes" "$(tt_out)"
	tt_new
	tt_eval $'if task_manifest_has path /x/llwl-exam-a; then echo yes; else echo no; fi' EXAM_TASK_ID=t1
	assert_eq "task_manifest_has: no manifest at all is a no, not an error" "0|no" "$(tt_rc)|$(tt_out)"
	m=$TT/llwl-exam-state/session.manifest
	tt_eval $'task_claim path /x/llwl-exam-a; task_claim path /x/llwl-exam-a; task_claim user llwl-exam-u' EXAM_TASK_ID=t1
	assert_eq "task_claim: records a line once, however often it is called" \
		"0|t1 path /x/llwl-exam-a|t1 user llwl-exam-u" "$(tt_rc)|$(tr '\n' '|' <"$m" | sed 's/|$//')"
	tt_eval $'task_claim path /x/llwl-exam-a' EXAM_TASK_ID=t2
	assert_eq "task_claim: another task still gets its own line for the same value" \
		"t2 path /x/llwl-exam-a" "$(tail -1 "$m")"
	tt_eval $'task_claim image busybox' EXAM_TASK_ID=t1
	assert_eq "task_claim: an unknown kind is refused like task_manifest_add, and nothing is written" \
		"1|3" "$(tt_rc)|$(wc -l <"$m" | tr -d ' ')"
}

# task_note_get PREFIX: the value of this task's newest note that starts with
# PREFIX, from a manifest that is trusted. A prefix is text, never a pattern.
test_note_get() {
	tt_new
	tt_write_mf "t1 note orig=20" "t2 note orig=99" "t1 note orig=30" "t1 note other=5" "t1 path /x/llwl-exam-a" "t1 note a.c=1" "standalone note orig=7"
	tt_eval $'task_note_get orig=' EXAM_TASK_ID=t1
	assert_eq "task_note_get: the newest of this task's notes with that prefix, not another task's" "0|30" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get other=' EXAM_TASK_ID=t1
	assert_eq "task_note_get: a different prefix finds its own note" "0|5" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get nothing=' EXAM_TASK_ID=t1
	assert_eq "task_note_get: no such note is rc 1 and prints nothing" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get "a.c="' EXAM_TASK_ID=t1
	assert_eq "task_note_get: the prefix is literal text (the dot is a dot)" "0|1" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get "a?c="' EXAM_TASK_ID=t1
	assert_eq "task_note_get: a glob character in the prefix matches nothing" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get "/x/llwl"' EXAM_TASK_ID=t1
	assert_eq "task_note_get: only note lines count, not a path line with the same text" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get orig=' EXAM_TASK_ID=t
	assert_eq "task_note_get: an id that is only a prefix of the owner does not match" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get orig='
	assert_eq "task_note_get: without EXAM_TASK_ID the owner is 'standalone'" "0|7" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get ""' EXAM_TASK_ID=t1
	assert_eq "task_note_get: an empty prefix is refused" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_note_get orig=' EXAM_TASK_ID=t1 EXAM_FAKE_EUID=99999
	assert_eq "task_note_get: a manifest that is not trusted is not believed" "1|" "$(tt_rc)|$(tt_out)"
	tt_new
	tt_eval $'task_note_get orig=' EXAM_TASK_ID=t1
	assert_eq "task_note_get: no manifest at all is rc 1, not an error" "1|" "$(tt_rc)|$(tt_out)"
}

# A unit whose file a learner removed (and daemon-reloaded) while it was running
# is still active, as not-found. disable --now cannot stop it; stop by name can.
test_teardown_standard_stops_unit_whose_file_is_gone() {
	tt_new
	tt_write_mf "t1 unit llwl-exam-a.service"
	tt_teardown t1 STUB_DISABLE_RC=1 STUB_ACTIVE_RC=0 STUB_STOP_WORKS=1
	assert_eq "unit with no file, still active: disable --now fails, stop is tried and works; reset, rc 0, line gone" \
		"0|MISSING|systemctl disable --now -- llwl-exam-a.service|systemctl stop -- llwl-exam-a.service|systemctl is-active --quiet -- llwl-exam-a.service|systemctl reset-failed -- llwl-exam-a.service|systemctl daemon-reload" \
		"$(tt_rc)|$(tt_mf)|$(tt_log)"
	tt_write_mf "t1 unit llwl-exam-a.service"
	: >"$TT/log"
	rm -f "$TT/db/stopped"
	tt_teardown t1 STUB_DISABLE_RC=1 STUB_ACTIVE_RC=0
	assert_eq "unit that stop does not stop either: still a failure, the line stays, stop was tried" \
		"1|t1 unit llwl-exam-a.service|yes|yes" \
		"$(tt_rc)|$(tt_mf)|$(tt_err_has 'could not remove unit')|$(grep -q '^systemctl stop' "$TT/log" && echo yes || echo no)"
}

# The links that start a unit at boot are only removed by "systemctl disable" for
# a unit whose file it can still find. The standard teardown removes the ones
# named like a unit on the manifest itself, dangling or not (a masked unit's
# link resolves), and no others.
test_teardown_standard_removes_boot_links_of_its_units() {
	local sd got
	tt_new
	sd=$TT/sd
	mkdir -p "$sd/multi-user.target.wants" "$sd/sockets.target.wants" "$sd/x.requires" "$sd/other.wants"
	ln -s "$sd/llwl-exam-a.service" "$sd/multi-user.target.wants/llwl-exam-a.service"
	ln -s /dev/null "$sd/x.requires/llwl-exam-a.service"
	ln -s "$sd/llwl-exam-b.service" "$sd/multi-user.target.wants/llwl-exam-b.service"
	ln -s "$sd/llwl-exam-a.service" "$sd/other.wants/llwl-exam-a2.service"
	: >"$sd/sockets.target.wants/llwl-exam-a.service"
	tt_write_mf "t1 unit llwl-exam-a.service" "t2 unit llwl-exam-c.service"
	tt_teardown t1 EXAM_SYSTEMD_DIR="$sd"
	got="$(tt_exists "$sd/multi-user.target.wants/llwl-exam-a.service")"
	got="$got $(tt_exists "$sd/x.requires/llwl-exam-a.service")"
	got="$got $(tt_exists "$sd/multi-user.target.wants/llwl-exam-b.service")"
	got="$got $(tt_exists "$sd/other.wants/llwl-exam-a2.service")"
	got="$got $(tt_exists "$sd/sockets.target.wants/llwl-exam-a.service")"
	assert_eq "teardown: the dangling and the /dev/null boot links of the manifest's unit go; another unit's, a lookalike name and a regular file stay" \
		"0|no no yes yes yes" "$(tt_rc)|$got"
	assert_eq "teardown: the unit line is dealt with, the other task's line stays" \
		"t2 unit llwl-exam-c.service" "$(tt_mf)"
}

test_task_refuse_unowned() {
	local d got
	tt_new
	d=$TT/own
	mkdir -p "$d"
	: >"$d/mine"
	: >"$d/theirs"
	ln -s "$d/nowhere" "$d/dangling"
	tt_write_mf "t1 path $d/mine" "t2 path $d/theirs"
	tt_eval $'task_refuse_unowned "$T_A" "$T_B"; echo fine' EXAM_TASK_ID=t1 T_A="$d/mine" T_B="$d/absent"
	assert_eq "task_refuse_unowned: a path on this task's manifest, and one that is absent, pass" "0|fine" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_refuse_unowned "$T_A"; echo fine' EXAM_TASK_ID=t1 T_A="$d/theirs"
	assert_eq "task_refuse_unowned: an existing path that is on only ANOTHER task's manifest is refused, with the reason" \
		"1|yes|no" "$(tt_rc)|$(tt_err_has 'theirs already exists and this task did not create it')|$(tt_has fine)"
	tt_eval $'task_refuse_unowned "$T_A"; echo fine' EXAM_TASK_ID=t1 T_A="$d/dangling"
	assert_eq "task_refuse_unowned: a dangling symlink that is not ours counts as existing" \
		"1|yes" "$(tt_rc)|$(tt_err_has 'dangling already exists')"
	got=$(tt_eval $'task_refuse_unowned "$T_A" "$T_B"; echo fine' EXAM_TASK_ID=t1 T_A="$d/absent" T_B="$d/theirs"; tt_rc)
	assert_eq "task_refuse_unowned: the second path is checked too" "1" "$got"
}

test_task_refuse_nondir() {
	local d
	tt_new
	d=$TT/nd
	mkdir -p "$d/dir"
	: >"$d/file"
	ln -s "$d/dir" "$d/link"
	tt_eval $'task_refuse_nondir "$T_A" "$T_B"; echo fine' T_A="$d/dir" T_B="$d/absent"
	assert_eq "task_refuse_nondir: a directory and an absent path pass" "0|fine" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_refuse_nondir "$T_A"; echo fine' T_A="$d/file"
	assert_eq "task_refuse_nondir: a regular file is refused" "1|yes" "$(tt_rc)|$(tt_err_has 'file is not a plain directory')"
	tt_eval $'task_refuse_nondir "$T_A"; echo fine' T_A="$d/link"
	assert_eq "task_refuse_nondir: a symlink, even to a directory, is refused" "1|yes" "$(tt_rc)|$(tt_err_has 'link is not a plain directory')"
}

test_task_replant_unit() {
	local d
	tt_new
	d=$TT/llwl-exam-state/rp
	mkdir -p "$d" "$TT/outside"
	: >"$d/dropin"
	: >"$d/unrecorded"
	: >"$TT/outside/recorded-but-not-allowed"
	tt_write_mf "t1 path $d/dropin" "t1 path $TT/outside/recorded-but-not-allowed"
	tt_eval $'task_replant_unit llwl-exam-a.service "$T_A" "$T_B" "$T_C"; echo fine' EXAM_TASK_ID=t1 \
		T_A="$d/dropin" T_B="$d/unrecorded" T_C="$TT/outside/recorded-but-not-allowed"
	assert_eq "task_replant_unit: the unit is stopped and reset; only the recorded, allowed path is removed" \
		"0|fine|systemctl stop -- llwl-exam-a.service|systemctl reset-failed -- llwl-exam-a.service|no yes yes" \
		"$(tt_rc)|$(tt_out)|$(tt_log)|$(tt_exists "$d/dropin") $(tt_exists "$d/unrecorded") $(tt_exists "$TT/outside/recorded-but-not-allowed")"
	tt_new
	tt_eval $'task_replant_unit llwl-exam-a.service; echo fine'
	assert_eq "task_replant_unit: with no paths it still stops and resets the unit" \
		"0|fine|systemctl stop -- llwl-exam-a.service|systemctl reset-failed -- llwl-exam-a.service" \
		"$(tt_rc)|$(tt_out)|$(tt_log)"
}

test_mountinfo_rows() {
	local f
	tt_new
	f=$TT/mountinfo
	cat >"$f" <<'MI'
22 1 8:1 / / rw,relatime shared:1 - ext4 /dev/vda1 rw
35 22 0:30 / /mnt/with\040space rw,relatime - tmpfs tmpfs rw
41 22 0:44 / /mnt/llwl-exam-nfs rw,relatime shared:9 master:2 - nfs4 127.0.0.1:/srv/llwl-exam-share rw,vers=4.2
not a mountinfo line
42 22 252:0 / /mnt/data rw - ext4 /dev/mapper/vg-data rw
MI
	tt_eval 'mountinfo_rows' EXAM_MOUNTINFO="$f"
	assert_eq "mountinfo_rows: ID POINT FSTYPE SOURCE, optional fields skipped, a line without ' - ' ignored, a space stays escaped" \
		"0|22 / ext4 /dev/vda1"$'\n'"35 /mnt/with\\040space tmpfs tmpfs"$'\n'"41 /mnt/llwl-exam-nfs nfs4 127.0.0.1:/srv/llwl-exam-share"$'\n'"42 /mnt/data ext4 /dev/mapper/vg-data" \
		"$(tt_rc)|$(tt_out)"
	tt_eval 'mountinfo_rows; echo end' EXAM_MOUNTINFO="$TT/none"
	assert_eq "mountinfo_rows: a file that cannot be read is an error, not silent" "no" "$(tt_has end)"
}

# tt_eval_closed_stdout CODE [VAR=value ...] -- tt_eval with the case's standard
# output going to a reader that has already gone, as when the runner is piped into
# something that exits early. Standard error and the status are kept as usual.
tt_eval_closed_stdout() {
	local code=$1 rc=0
	local -a extra=()
	shift
	while [[ $# -gt 0 ]]; do
		extra[${#extra[@]}]=$1
		shift
	done
	env -u EXAM_TASK_ID -u EXAM_TASK_QUIET -u EXAM_FAKE_ROOT -u EXAM_FINDMNT \
		PATH="$TSTUB:$PATH" TT_LOG="$TT/log" STUB_DB="$TT/db" TASK_COMMON="$TASKCOMMON" TT_B="$TT/bank" \
		EXAM_STATE_DIR="$TT/llwl-exam-state" EXAM_MANIFEST="$TT/llwl-exam-state/session.manifest" RUN_PRIV= \
		${extra[@]+"${extra[@]}"} \
		"$BASH" -c $'set -euo pipefail; source "$1"; source "$2"; eval "$3"' _ "$HERE/../exam/lib/exam-common.sh" "$TASKLIB" "$code" \
		<"$TT/in" 2>"$TT/stderr" | true || rc=$?
	printf '%s\n' "$rc" >"$TT/rc"
}

test_session_end_survives_a_closed_stdout() {
	tt_new
	tt_mk_task a
	printf '\n' >"$TT/in"
	# The first part writes to a file; only task_session_end faces the dead pipe,
	# and it waits until the reader has certainly exited.
	tt_eval_closed_stdout $'{ task_session_start; task_run "$TT_B/alpha/a.q"; } >"$TT_B/pre.out"
sleep 0.5
task_session_end' T_CHATTER=1
	assert_eq "session end with stdout closed: the teardown ran to the end (its last line is in the log)" \
		"1|1" "$(grep -c '^teardown a' "$TT/log" || true)|$(grep -c '^done-teardown a' "$TT/log" || true)"
	assert_eq "session end with stdout closed: the state dir and manifest are gone" "no" "$(tt_exists "$TT/llwl-exam-state")"
}

test_session_start_creates_private_manifest() {
	local s m
	tt_new
	s=$TT/fresh/llwl-exam-state
	tt_eval $'task_session_start; echo "$EXAM_MANIFEST"' EXAM_STATE_DIR="$s"
	m=$(tt_out)
	assert_eq "session start: rc 0, EXAM_MANIFEST is session-<pid>.manifest in the new state dir" \
		"0|yes|yes" "$(tt_rc)|$([[ $m == "$s"/session-*.manifest ]] && echo yes || echo no)|$(tt_exists "$m")"
	assert_eq "session start: the manifest is empty and mode 600" \
		"0|1" "$(wc -c <"$m" | tr -d ' ')|$(find "$m" -maxdepth 0 -perm 600 | wc -l | tr -d ' ')"
	assert_eq "session start: the state dir itself is not private (others can list the sessions in it)" \
		"1" "$(find "$s" -maxdepth 0 -perm -005 | wc -l | tr -d ' ')"
	: >"$TT/afile"
	tt_eval 'task_session_start' EXAM_STATE_DIR="$TT/afile/llwl-exam-state"
	assert_eq "session start: fails (non-zero, a message) when the state dir cannot be made" \
		"1|yes" "$(tt_rc)|$(tt_err_has 'could not create the task session')"
	tt_eval 'task_session_start' EXAM_STATE_DIR=relative/dir
	assert_eq "session start: a relative state dir is refused" "1|yes" "$(tt_rc)|$(tt_err_has 'absolute path')"
}

# tt_mk_task ID -- a task named ID in $TT/bank/alpha with a question header the
# runner accepts and four small scripts. They log to $TT_LOG and are steered by
# T_FAIL_SETUP=ID, T_FAIL_TEARDOWN=ID, T_CHECK_RC, T_CHECK_MARK and T_CHECK_SLEEP.
tt_mk_task() {
	local id=$1 d=$TT/bank/alpha
	mkdir -p "$d/$id.d"
	printf 'id: %s\ntopic: alpha\ntype: task\nscope: taught\ndifficulty: 2\nminutes: 5\nmodes: open,closed,live\nlinks: man chmod(1)\n---\nTHE QUESTION TEXT for %s.\n' \
		"$id" "$id" >"$d/$id.q"
	cat >"$d/$id.d/setup.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
source "$TASK_COMMON"
cat >/dev/null
printf 'setup %s manifest=%s state=%s\n' "$EXAM_TASK_ID" "$EXAM_MANIFEST" "$EXAM_STATE_DIR" >>"$TT_LOG"
mkdir -p "$EXAM_STATE_DIR/$EXAM_TASK_ID"
task_manifest_add path "$EXAM_STATE_DIR/$EXAM_TASK_ID"
if [[ ${T_FAIL_SETUP:-} == "$EXAM_TASK_ID" ]]; then
	echo "setup went wrong" >&2
	exit 1
fi
SCRIPT
	cat >"$d/$id.d/check.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
printf 'check %s uid=%s\n' "$EXAM_TASK_ID" "$(id -u)" >>"$TT_LOG"
if [[ -n ${T_CHECK_MARK:-} ]]; then : >"$T_CHECK_MARK"; fi
echo CHECK-STDOUT
echo CHECK-STDERR >&2
sleep "${T_CHECK_SLEEP:-0}"
exit "${T_CHECK_RC:-0}"
SCRIPT
	cat >"$d/$id.d/teardown.sh" <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
source "$TASK_COMMON"
printf 'teardown %s\n' "$EXAM_TASK_ID" >>"$TT_LOG"
if [[ -n ${T_CHATTER:-} ]]; then echo "chatter from the teardown"; fi
task_teardown_standard
if [[ -n ${T_CHATTER:-} ]]; then printf 'done-teardown %s\n' "$EXAM_TASK_ID" >>"$TT_LOG"; fi
[[ ${T_FAIL_TEARDOWN:-} != "$EXAM_TASK_ID" ]]
SCRIPT
	printf '#!/usr/bin/env bash\nexit 0\n' >"$d/$id.d/solve.sh"
}

# The task code common to the next few tests: open a session, run task a.
TT_RUN_A=$'task_session_start; rc=0; task_run "$TT_B/alpha/a.q" || rc=$?; echo "rc=$rc id=${EXAM_TASK_ID:-}"'

# ---------------------------------------------------------------------------
# exam/lib/task-docker.sh, against a stand-in docker (see TSTUB/docker above)
# ---------------------------------------------------------------------------

# tt_docker_db -- the stand-in's world: a container carrying the label, four that
# merely have a name like ours, and the three networks docker always has plus ours.
tt_docker_db() {
	printf '%s\n' "aaa1 learner-extra" "bbb2 llwl-exam-web" "ccc3 llwl-exam-web2" "ddd4 xllwl-exam-web" "eee5 llwl-exam-client" >"$TT/db/ps.all"
	printf '%s\n' "aaa1" >"$TT/db/ps.label"
	printf '%s\n' "n001 bridge" "n002 host" "n003 none" "n004 llwl-exam-net" "n005 llwl-exam-net2" >"$TT/db/net.all"
	: >"$TT/db/net.label"
}

test_task_docker_state() {
	tt_new
	tt_eval $'source "$TD"; rc=0; task_docker_state || rc=$?; echo "$rc"' TD="$TASKDOCKER"
	assert_eq "task_docker_state: installed and answering is 0" "0|0" "$(tt_rc)|$(tt_out)"
	tt_eval $'source "$TD"; rc=0; task_docker_state || rc=$?; echo "$rc"' TD="$TASKDOCKER" STUB_DOCKER_INFO_RC=1
	assert_eq "task_docker_state: installed but the daemon does not answer is 2" "0|2" "$(tt_rc)|$(tt_out)"
	tt_eval $'source "$TD"; rc=0; task_docker_state || rc=$?; echo "$rc"' TD="$TASKDOCKER" TASK_DOCKER_BIN=llwl-no-such-docker
	assert_eq "task_docker_state: not installed is 1" "0|1" "$(tt_rc)|$(tt_out)"
}

test_task_docker_pick() {
	tt_new
	tt_docker_db
	tt_eval $'source \"$TD\"; task_docker_pick container llwl.exam=con-t02 llwl-exam-web llwl-exam-client' TD="$TASKDOCKER"
	assert_eq "task_docker_pick: the label, plus the exact names listed, each once" \
		"0|aaa1 bbb2 eee5" "$(tt_rc)|$(tt_out | tr '\n' ' ' | sed 's/ $//')"
	assert_eq "task_docker_pick: a longer name (llwl-exam-web2), a prefixed one and an unlisted one are not picked" \
		"no|no|no" "$(tt_has ccc3)|$(tt_has ddd4)|$(tt_has zzz9)"
	assert_eq "task_docker_pick: the label is passed to docker as a whole key=value filter" \
		"yes" "$(grep -Fq 'filter label=llwl.exam=con-t02' "$TT/log" && echo yes || echo no)"
	tt_eval $'source \"$TD\"; task_docker_pick container llwl.exam=con-t02' TD="$TASKDOCKER"
	assert_eq "task_docker_pick: with no names, only what carries the label" "0|aaa1" "$(tt_rc)|$(tt_out)"
	tt_eval $'source \"$TD\"; task_docker_pick network llwl.exam=con-t02 bridge host none llwl-exam-net' TD="$TASKDOCKER"
	assert_eq "task_docker_pick: docker's own bridge, host and none are never picked by name; llwl-exam-net2 is not llwl-exam-net" \
		"0|n004" "$(tt_rc)|$(tt_out)"
	tt_eval $'source \"$TD\"; task_docker_pick volume x' TD="$TASKDOCKER"
	assert_eq "task_docker_pick: only containers and networks, nothing else" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'source \"$TD\"; task_docker_pick container llwl.exam=con-t02 llwl-exam-web' TD="$TASKDOCKER" STUB_DOCKER_PS_FAIL=1
	assert_eq "task_docker_pick: docker failing is a failure, not an empty answer" "1|" "$(tt_rc)|$(tt_out)"
}

test_task_docker_timeout() {
	tt_new
	tt_docker_db
	tt_eval $'source "$TD"; TASK_DOCKER=(fakepriv docker); task_docker_timeout 7 ps --all' TD="$TASKDOCKER"
	assert_eq "task_docker_timeout: the limit is applied after the privilege prefix, to docker itself" \
		"0|priv timeout --kill-after=5 7 docker ps --all|timeout --kill-after=5 7 docker ps --all" \
		"$(tt_rc)|$(grep '^priv ' "$TT/log")|$(grep '^timeout ' "$TT/log")"
	: >"$TT/log"
	tt_eval $'source "$TD"; task_docker_timeout 7 info' TD="$TASKDOCKER"
	assert_eq "task_docker_timeout: with plain docker there is no prefix" "0|timeout --kill-after=5 7 docker info" \
		"$(tt_rc)|$(grep '^timeout ' "$TT/log")"
}

test_task_docker_need_image() {
	tt_new
	printf '%s\n' 'alpine:3' 'ubuntu:24.04' >"$TT/db/images.present"
	tt_eval $'source "$TD"; task_docker_need_image alpine:3; echo fine' TD="$TASKDOCKER"
	assert_eq "task_docker_need_image: an image that is there passes" "0|fine" "$(tt_rc)|$(tt_out)"
	tt_eval $'source "$TD"; task_docker_need_image alpine:3.19; echo fine' TD="$TASKDOCKER"
	assert_eq "task_docker_need_image: another tag of the same image is not the image; the message says what to pull" \
		"1|yes|yes|no" "$(tt_rc)|$(tt_err_has 'needs the image alpine:3.19')|$(tt_err_has 'sudo docker pull alpine:3.19')|$(tt_has fine)"
	assert_eq "task_docker_need_image: it only looked (nothing was pulled or created)" "no|no" \
		"$(grep -Eq 'pull|create|run' "$TT/log" && echo yes || echo no)|$([[ -e $TT/db/forbidden ]] && echo yes || echo no)"
}

test_task_docker_remove() {
	tt_new
	tt_docker_db
	tt_eval $'source \"$TD\"; task_docker_remove container llwl.exam=con-t02 llwl-exam-web llwl-exam-client' TD="$TASKDOCKER"
	assert_eq "task_docker_remove: containers removed are the labelled one and the two exact names" \
		"0|rm --force --volumes -- aaa1;rm --force --volumes -- bbb2;rm --force --volumes -- eee5" \
		"$(tt_rc)|$(grep '^docker rm ' "$TT/log" | sed 's/^docker //' | tr '\n' ';' | sed 's/;$//')"
	assert_eq "task_docker_remove: the lookalikes are still there" \
		"ccc3 llwl-exam-web2;ddd4 xllwl-exam-web" "$(tr '\n' ';' <"$TT/db/ps.all" | sed 's/;$//')"
	assert_eq "task_docker_remove: it says what it removed, by name" "yes|yes" \
		"$(tt_has 'removing container llwl-exam-web (bbb2)')|$(tt_has 'removing container learner-extra')"
	assert_eq "task_docker_remove: nothing but rm and the lookups was ever asked of docker" "no" \
		"$([[ -e $TT/db/forbidden ]] && echo yes || echo no)"

	tt_new
	tt_docker_db
	printf '%s\n' n004 >"$TT/db/net.fail"
	tt_eval $'source \"$TD\"; task_docker_remove network llwl.exam=con-t02 llwl-exam-net' TD="$TASKDOCKER"
	assert_eq "task_docker_remove: a network docker refuses to remove is reported with docker's reason, and fails the call" \
		"1|yes|yes" "$(tt_rc)|$(tt_err_has 'could not remove network llwl-exam-net')|$(tt_err_has 'active endpoints')"
	assert_eq "task_docker_remove: it did not force it (no disconnect, no other network touched)" "no|no" \
		"$(grep -Fq 'disconnect' "$TT/log" && echo yes || echo no)|$([[ -e $TT/db/forbidden ]] && echo yes || echo no)"

	tt_new
	tt_docker_db
	printf '%s\n' bbb2 >"$TT/db/rm.fail"
	tt_eval $'source \"$TD\"; task_docker_remove container llwl.exam=con-t02 llwl-exam-web llwl-exam-client' TD="$TASKDOCKER"
	assert_eq "task_docker_remove: one container failing does not stop the rest; the call fails" \
		"1|yes|rm --force --volumes -- aaa1;rm --force --volumes -- bbb2;rm --force --volumes -- eee5" \
		"$(tt_rc)|$(tt_err_has 'could not remove container llwl-exam-web')|$(grep '^docker rm ' "$TT/log" | sed 's/^docker //' | tr '\n' ';' | sed 's/;$//')"

	tt_new
	tt_docker_db
	tt_eval $'source \"$TD\"; task_docker_remove container llwl.exam=con-t02 llwl-exam-web' TD="$TASKDOCKER" STUB_DOCKER_PS_FAIL=1
	assert_eq "task_docker_remove: docker will not list, so nothing is removed and the call fails" \
		"1|yes|0" "$(tt_rc)|$(tt_err_has 'would not list containers')|$(grep -c '^docker rm ' "$TT/log" | tr -d ' ')"
}

test_task_docker_report_images() {
	tt_new
	printf '%s\n' "img1 repo:one" "img2 repo:two" >"$TT/db/img.tagged"
	printf '%s\n' "img3 <none>:<none>" "img1 repo:one" >"$TT/db/img.dangling"
	tt_eval $'source \"$TD\"; task_docker_report_images llwl.exam=con-t01' TD="$TASKDOCKER"
	assert_eq "task_docker_report_images: tagged and untagged images are named once each, with the command to remove them" \
		"0|yes|yes|yes" "$(tt_rc)|$(tt_err_has 'repo:one    remove it yourself with: sudo docker rmi img1')|$(tt_err_has 'sudo docker rmi img2')|$(tt_err_has 'sudo docker rmi img3')"
	assert_eq "task_docker_report_images: it never removes one" "no|no" \
		"$(grep -Eq 'rmi|image rm' "$TT/log" && echo yes || echo no)|$([[ -e $TT/db/forbidden ]] && echo yes || echo no)"
	tt_new
	tt_eval $'source \"$TD\"; task_docker_report_images llwl.exam=con-t01' TD="$TASKDOCKER"
	assert_eq "task_docker_report_images: nothing to report, nothing said" "0|" "$(tt_rc)|$(cat "$TT/stderr")"
}

test_task_record_get() {
	local f
	tt_new
	f=$TT/record
	printf '%s\n' 'token=abc' 'nonce=n=1=x' 'token2=zzz' 'empty=' 'token=again' >"$f"
	printf 'last=noeol' >>"$f"
	tt_eval $'task_record_get "$T_F" token; task_record_get "$T_F" nonce; task_record_get "$T_F" token2; task_record_get "$T_F" last' T_F="$f"
	assert_eq "task_record_get: the value after the first '=', the first of a repeated key, a key that is a prefix of another, and a last line with no newline" \
		"0|abc|n=1=x|zzz|noeol" "$(tt_rc)|$(tt_out | tr '\n' '|' | sed 's/|$//')"
	tt_eval $'task_record_get "$T_F" empty; echo "rc=$?"' T_F="$f"
	assert_eq "task_record_get: a key with an empty value prints an empty line and succeeds" "0|rc=0|" "$(tt_rc)|$(tt_out | tr '\n' '|' | sed 's/^|//')"
	tt_eval $'task_record_get "$T_F" missing' T_F="$f"
	assert_eq "task_record_get: a key that is not there fails and prints nothing" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_record_get "$T_F" tok' T_F="$f"
	assert_eq "task_record_get: part of a key is not a key" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_record_get "$T_F" ""' T_F="$f"
	assert_eq "task_record_get: an empty key matches nothing" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_record_get "$T_F" token' T_F="$TT/no-such-file"
	assert_eq "task_record_get: a file that is not there fails" "1|" "$(tt_rc)|$(tt_out)"
	tt_eval $'task_record_get "$T_F" ".*"' T_F="$f"
	assert_eq "task_record_get: the key is literal text, never a pattern" "1|" "$(tt_rc)|$(tt_out)"
}

test_task_run_status_mapping() {
	local s
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-state
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A"
	assert_eq "task_run: check.sh passing -> 0; the ready line once; the question is not reprinted; check output shown" \
		"rc=0 id=a|1|0|yes|yes" \
		"$(grep '^rc=' "$TT/stdout")|$(grep -c '^The machine is ready. Work on it, then press Enter to check.$' "$TT/stdout" || true)|$(grep -c 'THE QUESTION TEXT' "$TT/stdout" || true)|$(tt_has CHECK-STDOUT)|$(tt_err_has CHECK-STDERR)"
	assert_eq "task_run: setup got the session manifest, the task id and the state dir; check ran as the current user" \
		"setup a manifest=$TT/llwl-exam-state/session-NNN.manifest state=$s|check a uid=$(id -u)" \
		"$(sed -n 1p "$TT/log" | sed 's/session-[0-9]*/session-NNN/')|$(sed -n 2p "$TT/log")"
	assert_eq "task_run: the Enter was not eaten by setup.sh's 'cat' (stdin is closed to it)" \
		"2" "$(wc -l <"$TT/log" | tr -d ' ')"
	tt_eval "$TT_RUN_A" T_CHECK_RC=1
	assert_eq "task_run: check.sh failing -> 1" "rc=1 id=a" "$(grep '^rc=' "$TT/stdout")"
	tt_eval "$TT_RUN_A" T_CHECK_RC=7
	assert_eq "task_run: any non-zero check status is a 1" "rc=1 id=a" "$(grep '^rc=' "$TT/stdout")"
	: >"$TT/in"
	: >"$TT/log"
	tt_eval "$TT_RUN_A"
	assert_eq "task_run: end of input at the prompt -> 3, and check.sh never ran" \
		"rc=3 id=a|setup a" "$(grep '^rc=' "$TT/stdout")|$(tt_log | sed 's/ manifest=.*//')"
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A" EXAM_TASK_QUIET=1
	assert_eq "task_run: EXAM_TASK_QUIET=1 shows nothing from check.sh, which still ran and passed" \
		"rc=0 id=a|no|no" "$(grep '^rc=' "$TT/stdout")|$(tt_has CHECK-STDOUT)|$(tt_err_has CHECK-STDERR)"
}

test_task_run_setup_failure_and_teardown() {
	tt_new
	tt_mk_task a
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A"$'; task_session_end; echo "end=$?"' T_FAIL_SETUP=a
	assert_eq "setup failing -> task_run 3, a note, setup's own error shown, check never ran" \
		"rc=3 id=a|yes|yes|no" \
		"$(grep '^rc=' "$TT/stdout")|$(tt_has 'setting up this task failed')|$(tt_err_has 'setup went wrong')|$(tt_has CHECK-STDOUT)"
	assert_eq "setup failing: teardown still runs for it, and nothing is left behind" \
		"setup a|teardown a|end=0|no" \
		"$(tt_log | sed 's/ manifest=.*|/|/')|$(grep '^end=' "$TT/stdout" | head -1)|$(tt_exists "$TT/llwl-exam-state")"
}

test_task_run_refuses_to_run_check_as_root() {
	tt_new
	tt_mk_task a
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A" EXAM_FAKE_ROOT=1
	assert_eq "task_run as root: 3, a message, and neither setup nor check ran" \
		"rc=3 id=|yes|0" "$(grep '^rc=' "$TT/stdout")|$(tt_err_has 'refusing to run a task as root')|$(wc -c <"$TT/log" | tr -d ' ')"
	printf '\n' >"$TT/in"
	tt_eval $'rc=0; task_run "$TT_B/alpha/a.q" || rc=$?; echo "rc=$rc"'
	assert_eq "task_run with no session open: 3 and nothing ran" \
		"rc=3|0" "$(grep '^rc=' "$TT/stdout")|$(wc -c <"$TT/log" | tr -d ' ')"
	printf '\n' >"$TT/in"
	rm "$TT/bank/alpha/a.d/check.sh"
	tt_eval "$TT_RUN_A"
	assert_eq "task_run: a task without check.sh is skipped with a note before setup runs" \
		"rc=3 id=|yes|0" "$(grep '^rc=' "$TT/stdout")|$(tt_has 'missing check.sh')|$(wc -c <"$TT/log" | tr -d ' ')"
}

test_task_run_privilege_only_for_setup_and_teardown() {
	tt_new
	tt_mk_task a
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A; task_session_end" RUN_PRIV="$TSTUB/fakepriv"
	assert_eq "RUN_PRIV prefixes setup, teardown and the manifest work, but never check.sh" \
		"2|2|0" \
		"$(grep -c 'priv env .* bash .*/setup.sh\|priv env .* bash .*/teardown.sh' "$TT/log" || true)|$(grep -c '^priv mkdir\|^priv bash -c' "$TT/log" || true)|$(grep -c '^priv.*check.sh' "$TT/log" || true)"
}

test_session_end_reverse_twice_and_failed_setup() {
	tt_new
	tt_mk_task a
	tt_mk_task b
	tt_mk_task c
	printf '\n\n' >"$TT/in"
	tt_eval $'task_session_start
rc=0; task_run "$TT_B/alpha/a.q" || rc=$?
task_run "$TT_B/alpha/c.q" || rc=$?
task_run "$TT_B/alpha/b.q" || rc=$?
echo "rc=$rc"
task_session_end; echo "end1=$?"
task_session_end; echo "end2=$?"' T_FAIL_SETUP=c
	assert_eq "session end: teardown in reverse (b, c with its failed setup, a), then nothing more on the second call" \
		"teardown b|teardown c|teardown a" "$(grep '^teardown' "$TT/log" | tr '\n' '|' | sed 's/|$//')"
	assert_eq "session end: rc 0 both times, and the state dir and manifest are gone" \
		"end1=0|end2=0|no" "$(grep '^end' "$TT/stdout" | tr '\n' '|')$(tt_exists "$TT/llwl-exam-state")"
	assert_eq "session end: the second call ran no teardown (3 in all)" "3" "$(grep -c '^teardown' "$TT/log" || true)"
	tt_new
	tt_mk_task a
	tt_mk_task b
	printf '\n\n' >"$TT/in"
	tt_eval $'task_session_start
task_run "$TT_B/alpha/a.q"
task_run "$TT_B/alpha/b.q"
rc=0; task_session_end || rc=$?; echo "end=$rc"' T_FAIL_TEARDOWN=b
	assert_eq "session end: a failing teardown is warned about, the rest still run, and it returns 1" \
		"teardown b|teardown a|end=1|yes" \
		"$(grep '^teardown' "$TT/log" | tr '\n' '|' | sed 's/|$//')|$(grep '^end=' "$TT/stdout")|$(tt_err_has 'did not finish cleanly')"
	tt_new
	tt_eval 'task_session_end; echo "end=$?"'
	assert_eq "session end before any session start: rc 0, nothing created" \
		"end=0|0|no" "$(cat "$TT/stdout")|$(wc -c <"$TT/log" | tr -d ' ')|$(tt_exists "$TT/llwl-exam-state/x")"
}

# The runner exports EXAM_TASK_QUIET for closed book only.
test_run_closed_mode_exports_task_quiet() {
	local lib=$TMP/stub-task-quiet.sh got="" mode
	cat >"$lib" <<'STUB'
task_session_start() { return 0; }
task_session_end() { return 0; }
task_run() {
	printf 'quiet=%s\n' "${EXAM_TASK_QUIET-unset}" >>"$STUB_LOG"
	return 0
}
STUB
	for mode in open closed live; do
		run_exam $'\n\n' EXAM_TASK_LIB="$lib" --mode "$mode" --topics alpha --type task --seed 1
		got="$got$(tr -d '\n' <"$STUB_LOG") "
	done
	assert_eq "runner: EXAM_TASK_QUIET is 1 in closed mode and unset in open and live" \
		"quiet=unset quiet=1 quiet=unset " "$got"
	run_exam $'\n\n' EXAM_TASK_LIB="$lib" EXAM_TASK_QUIET=1 --mode open --topics alpha --type task --seed 1
	assert_eq "runner: an EXAM_TASK_QUIET=1 left in the environment does not hide an open run's checks" \
		"quiet=unset" "$(tr -d '\n' <"$STUB_LOG")"
}

# The case the earlier runner test could not reach: Ctrl-C while a real, foreground
# check.sh is running. bash holds the INT until that child ends, then the runner
# must exit 130, record the task as skipped, and tear the session down once.
test_run_sigint_while_check_is_running() {
	local fifo tsv pid tries rc=0
	tt_new
	tt_mk_task st-1
	fifo=$TT/fifo
	mkfifo "$fifo"
	RUN_N=$((RUN_N + 1))
	RES=$TT/results
	(
		set -m
		exec 3<>"$fifo"
		env EXAM_BANK="$TT/bank" EXAM_RESULTS="$RES" EXAM_UNAME=Linux PATH="$TSTUB:$PATH" TT_LOG="$TT/log" \
			STUB_DB="$TT/db" TASK_COMMON="$TASKCOMMON" EXAM_STATE_DIR="$TT/llwl-exam-state" RUN_PRIV= \
			T_CHECK_MARK="$TT/check.started" T_CHECK_SLEEP=1 \
			"$BASH" "$EXAMSH" --mode open --type task --seed 1 <&3 >"$TT/run.out" 2>"$TT/run.err" &
		pid=$!
		tries=0
		while ! grep -q 'press Enter to check' "$TT/run.out" 2>/dev/null; do
			tries=$((tries + 1))
			if ((tries > 100)) || ! kill -0 "$pid" 2>/dev/null; then break; fi
			sleep 0.1
		done
		printf '\n' >&3
		tries=0
		while [[ ! -f $TT/check.started ]]; do
			tries=$((tries + 1))
			if ((tries > 100)) || ! kill -0 "$pid" 2>/dev/null; then break; fi
			sleep 0.1
		done
		kill -INT "$pid" 2>/dev/null || true
		wait "$pid" 2>/dev/null || rc=$?
		printf '%s\n' "$rc" >"$TT/run.rc"
	) 2>/dev/null
	tsv=$(sed -n 's/^results: //p' "$TT/run.out" | sed -n 1p)
	assert_eq "SIGINT during check.sh: exit 130, the task is recorded skipped" \
		"130|st-1 skipped - -" "$(cat "$TT/run.rc")|$(awk -F'\t' 'NR == 2 { print $1 " " $4 " " $5 " " $7 }' "$tsv")"
	assert_eq "SIGINT during check.sh: setup, check and exactly one teardown; the state dir is gone" \
		"1|1|1|no" \
		"$(grep -c '^setup' "$TT/log" || true)|$(grep -c '^check' "$TT/log" || true)|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$TT/llwl-exam-state")"
}

# Ctrl-C while the end-of-exam teardown runs must not cut it short: the runner
# ignores INT from the moment cleanup starts, and so does what it runs. The stub
# session end sleeps in a child process, as a real teardown runs sudo.
test_run_int_during_final_teardown_is_ignored() {
	local lib=$TMP/stub-task-slow.sh pid tries rc=0
	cat >"$lib" <<'STUB'
task_session_start() { printf 'start\n' >>"$STUB_LOG"; }
task_session_end() {
	printf 'end\n' >>"$STUB_LOG"
	sleep 2
	printf 'end-done\n' >>"$STUB_LOG"
}
task_run() { return 0; }
STUB
	: >"$STUB_LOG"
	RUN_N=$((RUN_N + 1))
	RES=$TMP/run-$RUN_N
	(
		set -m
		env EXAM_BANK="$BANK" EXAM_RESULTS="$RES" EXAM_UNAME=Linux EXAM_TASK_LIB="$lib" STUB_LOG="$STUB_LOG" \
			"$BASH" "$EXAMSH" --topics alpha --type task --seed 1 </dev/null >"$TMP/slow.out" 2>&1 &
		pid=$!
		tries=0
		while ! grep -qx end "$STUB_LOG" 2>/dev/null; do
			tries=$((tries + 1))
			if ((tries > 100)) || ! kill -0 "$pid" 2>/dev/null; then break; fi
			sleep 0.1
		done
		kill -INT -- "-$pid" 2>/dev/null || true
		wait "$pid" 2>/dev/null || rc=$?
		printf '%s\n' "$rc" >"$TMP/slow.rc"
	) 2>/dev/null
	assert_eq "INT to the process group during the final teardown: it still runs to the end, exit 0" \
		"start|end|end-done|0" "$(tr '\n' '|' <"$STUB_LOG" | sed 's/|$//')|$(cat "$TMP/slow.rc")"
}

# Each task is torn down as soon as it has its verdict (task_finish): after the
# verdict in open and closed mode, after the explain-it-back pause in live mode,
# and straight away when it could not run.
test_run_task_finish_after_verdict() {
	local lib=$TMP/stub-task-finish.sh mode rc got=""
	cat >"$lib" <<'STUB'
task_session_start() { printf 'start\n' >>"$STUB_LOG"; }
task_session_end() { printf 'end\n' >>"$STUB_LOG"; }
task_run() {
	printf 'run\n' >>"$STUB_LOG"
	return "${STUB_TASK_RC:-0}"
}
task_finish() {
	printf 'finish\n' >>"$STUB_LOG"
	echo FINISH-MARK
}
STUB
	for mode in open closed live; do
		for rc in 0 1 3; do
			run_exam $'\n' EXAM_TASK_LIB="$lib" STUB_TASK_RC="$rc" --mode "$mode" --topics alpha --type task --seed 1
			got="$got$mode/$rc:$(tr '\n' ' ' <"$STUB_LOG" | sed 's/ $//');"
		done
	done
	assert_eq "runner: task_finish once per task, after the verdict, before the session ends, in every mode" \
		"$(for mode in open closed live; do for rc in 0 1 3; do printf '%s/%s:start run finish end;' "$mode" "$rc"; done; done)" "$got"
	run_exam '' EXAM_TASK_LIB="$lib" --mode live --topics alpha --type task --seed 1
	assert_eq "live: end of input at the explain-it-back pause: no task_finish, the session end tears it down" \
		"start run end" "$(tr '\n' ' ' <"$STUB_LOG" | sed 's/ $//')"
	run_exam $'\n' EXAM_TASK_LIB="$lib" --mode live --topics alpha --type task --seed 1
	assert_eq "live: task_finish runs after the explain-it-back pause line" \
		"yes" "$([[ $(r_line 'Talk me through') -gt 0 && $(r_line FINISH-MARK) -gt $(r_line 'Talk me through') ]] && echo yes || echo no)"
}

test_task_finish_tears_down_now() {
	tt_new
	tt_mk_task a
	tt_mk_task b
	printf '\n\n' >"$TT/in"
	tt_eval $'task_session_start
task_run "$TT_B/alpha/a.q" || true
echo "after-check"
task_finish; echo "finish=$?"
echo "left=${#TASK_STARTED_IDS[@]} manifest=$([[ -f $EXAM_MANIFEST ]] && echo yes || echo no) size=$(wc -c <"$EXAM_MANIFEST" | tr -d \' \') a=$([[ -e $EXAM_STATE_DIR/a ]] && echo yes || echo no)"
task_run "$TT_B/alpha/b.q" || true
echo "b=$([[ -e $EXAM_STATE_DIR/b ]] && echo yes || echo no)"
task_session_end; echo "end=$?"'
	assert_eq "task_finish: the task is torn down right after its check, and dropped from the list" \
		"finish=0|left=0 manifest=yes size=0 a=no|b=yes|end=0" \
		"$(grep '^finish=' "$TT/stdout")|$(grep '^left=' "$TT/stdout")|$(grep '^b=' "$TT/stdout")|$(grep '^end=' "$TT/stdout")"
	assert_eq "task_finish: a torn down once, b torn down by the session end; nothing is left" \
		"teardown a|teardown b|no" "$(grep '^teardown' "$TT/log" | tr '\n' '|' | sed 's/|$//')|$(tt_exists "$TT/llwl-exam-state")"
	tt_new
	tt_mk_task a
	printf '\n' >"$TT/in"
	tt_eval $'task_session_start
task_run "$TT_B/alpha/a.q" || true
rc=0; task_finish || rc=$?; echo "finish=$rc left=${#TASK_STARTED_IDS[@]}"
task_session_end || true' T_FAIL_TEARDOWN=a
	assert_eq "task_finish: a teardown that fails keeps the task on the list, and the session end tries again" \
		"finish=1 left=1|2|yes" \
		"$(grep '^finish=' "$TT/stdout")|$(grep -c '^teardown a' "$TT/log" || true)|$(tt_err_has 'tries again when it ends')"
	tt_new
	tt_mk_task a
	tt_mk_task b
	rm "$TT/bank/alpha/b.d/check.sh"
	printf '\n' >"$TT/in"
	tt_eval $'task_session_start
task_run "$TT_B/alpha/a.q" || true
task_finish
task_run "$TT_B/alpha/b.q" || true
task_finish; echo "finish=$?"
task_finish; echo "again=$?"
task_session_end'
	assert_eq "task_finish: after a task that never got on the list, and a second time, it does nothing" \
		"finish=0|again=0|1" "$(grep '^finish=' "$TT/stdout")|$(grep '^again=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)"
}

# EXAM_STATE_DIR must be named llwl-exam...: a typo such as EXAM_STATE_DIR=/etc
# would otherwise make everything under it deletable and rmdir-able.
test_state_dir_floor() {
	tt_new
	mkdir -p "$TT/state/x"
	tt_eval $'rc=0; task_session_start || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$TT/state/new"
	assert_eq "a state dir not named llwl-exam...: session start refuses and makes nothing" \
		"rc=1|yes|no" "$(grep '^rc=' "$TT/stdout")|$(tt_err_has 'llwl-exam')|$(tt_exists "$TT/state/new")"
	assert_eq "a state dir not named llwl-exam...: paths inside it are not allowed (llwl-exam- names still are)" \
		"no yes" "$(tt_allowed "$TT/state/x" EXAM_STATE_DIR="$TT/state") $(tt_allowed "$TT/state/llwl-exam-x" EXAM_STATE_DIR="$TT/state")"
	mkdir -p "$TT/empty"
	tt_eval $'task_state_cleanup; task_recover_stale; echo "rc=$?"' EXAM_STATE_DIR="$TT/empty"
	assert_eq "a state dir not named llwl-exam...: cleanup never rmdirs it" "rc=0|yes" "$(grep '^rc=' "$TT/stdout")|$(tt_exists "$TT/empty")"
	assert_eq "llwl-exam itself and llwl-exam-anything are fine" \
		"yes yes" "$(tt_allowed "$TT/llwl-exam/x" EXAM_STATE_DIR="$TT/llwl-exam") $(tt_allowed "$TT/llwl-exam-st/x" EXAM_STATE_DIR="$TT/llwl-exam-st")"
}

# ---------------------------------------------------------------------------
# net-t02's lib.sh: what the exports files hold, and which NFS units run.
# Its file names are plain variables, pointed here at temporary files; the
# commands run from a directory with files in it, so an unquoted * would glob.
# ---------------------------------------------------------------------------

NET02_LIB=$HERE/../exam/bank/networking/net-t02.d/lib.sh

# tt_net CODE -- run CODE with net-t02's lib.sh loaded, its exports files in
# $TT/etc and a systemctl that prints $TT/units (or fails, with STUB_SC_FAIL=1).
tt_net() {
	local rc=0
	mkdir -p "$TT/cwd" "$TT/netbin" "$TT/etc/exports.d"
	: >"$TT/cwd/a-file"
	: >"$TT/cwd/b-file"
	cat >"$TT/netbin/systemctl" <<'STUB'
#!/usr/bin/env bash
[[ -z ${STUB_SC_FAIL:-} ]] || exit 1
cat "$STUB_UNITS" 2>/dev/null || true
STUB
	chmod +x "$TT/netbin/systemctl"
	(cd "$TT/cwd" && env PATH="$TT/netbin:$PATH" STUB_UNITS="$TT/units" "$@" "$BASH" -c \
		$'set -euo pipefail; source "$1"; EXPORTS_MAIN=$2/exports; EXPORTS_DIR=$2/exports.d; EXPORT_FILE=$EXPORTS_DIR/llwl-exam-share.exports; eval "$3"' \
		_ "$NET02_LIB" "$TT/etc" "$T_CODE") >"$TT/stdout" 2>"$TT/stderr" || rc=$?
	printf '%s\n' "$rc" >"$TT/rc"
}

test_net02_config_scan() {
	tt_new
	mkdir -p "$TT/etc/exports.d"
	printf '%s\n' '# a comment line' '/srv/a 10.0.0.1(rw) host2   # trailing comment' '/srv/b' '/srv/c *(ro)' '/srv/d/ 127.0.0.1(ro,sync)' '' >"$TT/etc/exports"
	printf '%s\n' '/srv/e  *' >"$TT/etc/exports.d/other.exports"
	printf '%s\n' '/srv/llwl-exam-share 192.0.2.0/24(ro)' >"$TT/etc/exports.d/llwl-exam-share.exports"
	T_CODE=$'_config_scan "$EXPORT_FILE"' tt_net
	assert_eq "_config_scan: one row per client, options split off, a path-only line is * (as exportfs reads it), * never globs, the excluded file skipped" \
		"0|/srv/a 10.0.0.1 rw|/srv/a host2 |/srv/b * |/srv/c * ro|/srv/d 127.0.0.1 ro,sync|/srv/e * " \
		"$(tt_rc)|$(tr '\n' '|' <"$TT/stdout" | sed 's/|$//')"
	printf '%s\n' '/srv/llwl-exam-share' >"$TT/etc/exports"
	rm "$TT/etc/exports.d/other.exports"
	T_CODE=$'config_entries; echo "live=$(foreign_live_exports)"' tt_net
	assert_eq "a path-only line for the share counts as exported to everyone (config_entries, foreign_live_exports)" \
		"0|* |192.0.2.0/24 ro|live=/srv/llwl-exam-share * " "$(tt_rc)|$(tr '\n' '|' <"$TT/stdout" | sed 's/|$//')"
}

test_net02_nfs_active_units() {
	tt_new
	printf '%s\n' 'nfs-server.service loaded active exited NFS server and services' \
		'rpcbind.socket loaded active listening RPCbind Server Activation Socket' \
		'nfs-home.mount loaded active mounted /nfs/home' \
		'rpc-data.mount loaded active mounted /rpc/data' \
		'proc-fs-nfsd.mount loaded active mounted NFSD configuration filesystem' \
		'var-lib-nfs-rpc_pipefs.mount loaded active mounted RPC Pipe File System' \
		'run-rpc_pipefs.mount loaded active mounted RPC Pipe File System' \
		'nfs-client.target loaded active active NFS client services' >"$TT/units"
	T_CODE='nfs_active_units' tt_net
	assert_eq "nfs_active_units: services and sockets, and only the two NFS mounts by name (never nfs-home.mount)" \
		"0|nfs-server.service|rpcbind.socket|proc-fs-nfsd.mount|var-lib-nfs-rpc_pipefs.mount|run-rpc_pipefs.mount" \
		"$(tt_rc)|$(tr '\n' '|' <"$TT/stdout" | sed 's/|$//')"
	T_CODE=$'rc=0; out=$(nfs_active_units) || rc=$?; echo "rc=$rc out=$out"' tt_net STUB_SC_FAIL=1
	assert_eq "nfs_active_units: a failing systemctl is a failure, not an empty list" \
		"rc=1 out=" "$(cat "$TT/stdout")"
}

# ---------------------------------------------------------------------------
# The two functions that rewrite system files: sto-t01's fstab_rewrite (with
# fstab_is_ours) and net-t02's strip_share_lines, on temporary files. The parts
# of fstab_rewrite past its first two refusals need GNU chown/chmod
# --reference, GNU diff and findmnt, so they run on Linux only.
# ---------------------------------------------------------------------------

STO01_LIB=$HERE/../exam/bank/storage/sto-t01.d/lib.sh

# tt_lib LIB [VAR=value ...] -- run $T_CODE with task-common.sh and LIB loaded,
# from $TT/cwd. Output, errors and status as tt_eval.
tt_lib() {
	local lib=$1 rc=0
	shift
	mkdir -p "$TT/cwd"
	(cd "$TT/cwd" && env "$@" "$BASH" -c $'set -euo pipefail; source "$1"; source "$2"; eval "$3"' \
		_ "$TASKCOMMON" "$lib" "$T_CODE") >"$TT/stdout" 2>"$TT/stderr" || rc=$?
	printf '%s\n' "$rc" >"$TT/rc"
}

tt_same() { if cmp -s "$1" "$2"; then echo same; else echo differs; fi; }

test_sto01_fstab_is_ours() {
	tt_new
	cat >"$TT/lines" <<'LINES'
# llwl-exam sto-t01: archive disk, listed before the disk is installed
UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/llwl-exam-archive ext4 defaults 0 2
UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/elsewhere ext4 defaults 0 2
  /dev/sdb1   /mnt/llwl-exam-archive  ext4 defaults,nofail 0 0
#UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/llwl-exam-archive ext4 defaults 0 2
# # UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/llwl-exam-archive
# notes: /mnt/llwl-exam-archive is the archive disk
#/dev/sdb1 /mnt/llwl-exam-archive ext4 defaults 0 2
UUID=aaaa-bbbb / ext4 defaults 0 1
/swap.img none swap sw 0 0

LINES
	T_CODE=$'while IFS= read -r l; do if fstab_is_ours "$l"; then printf y; else printf n; fi; done <"$T_LINES"' \
		tt_lib "$STO01_LIB" T_LINES="$TT/lines"
	assert_eq "fstab_is_ours: marker, planted line, its device elsewhere, its mount point edited, commented copies of the device: ours; a comment naming the directory, other entries, blank: not" \
		"0|yyyyyynnnnn" "$(tt_rc)|$(cat "$TT/stdout")"
}

test_sto01_fstab_rewrite_refusals() {
	tt_new
	printf 'UUID=aaaa / ext4 defaults 0 1\n' >"$TT/real"
	ln -s "$TT/real" "$TT/fstab"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" "$MARKER" "$LINE" || rc=$?; echo "rc=$rc"' \
		tt_lib "$STO01_LIB" T_F="$TT/fstab"
	assert_eq "fstab_rewrite: a symlinked fstab is refused and its target untouched" \
		"rc=1|yes|UUID=aaaa / ext4 defaults 0 1|no" \
		"$(cat "$TT/stdout")|$(tt_err_has 'not a plain file')|$(cat "$TT/real")|$(tt_exists "$TT/fstab.tmp")"
	rm "$TT/fstab"
	printf 'UUID=aaaa / ext4 defaults 0 1' >"$TT/fstab"
	cp "$TT/fstab" "$TT/orig"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" "$MARKER" "$LINE" || rc=$?; echo "rc=$rc"' \
		tt_lib "$STO01_LIB" T_F="$TT/fstab"
	assert_eq "fstab_rewrite: a file with no newline at the end is refused, unchanged, no temporary file" \
		"rc=1|yes|same|no" "$(cat "$TT/stdout")|$(tt_err_has 'does not end with a newline')|$(tt_same "$TT/fstab" "$TT/orig")|$(tt_exists "$TT/fstab.tmp")"
}

test_sto01_fstab_rewrite_linux() {
	local f o mark line
	if [[ $(uname -s) != Linux ]] || ! command -v findmnt >/dev/null 2>&1; then
		skip "fstab_rewrite plant/teardown/refusal cases: Linux only (GNU chown --reference, GNU diff, findmnt)"
		return 0
	fi
	tt_new
	f=$TT/fstab
	o=$TT/orig
	mark='# llwl-exam sto-t01: archive disk, listed before the disk is installed'
	line='UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/llwl-exam-archive ext4 defaults 0 2'
	printf '%s\n' '# /etc/fstab: static file system information.' 'LABEL=root / ext4 defaults 0 1' '/swap.img none swap sw 0 0' >"$o"
	cp "$o" "$f"
	chmod 640 "$f"
	ln "$f" "$TT/before"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" "$MARKER" "$LINE" || rc=$?; echo "rc=$rc"' \
		tt_lib "$STO01_LIB" T_F="$f"
	assert_eq "fstab_rewrite plant: rc 0, the two lines appended, the old file is the backup, renamed into place (new inode), same mode and owner, no temporary file" \
		"rc=0|$(cat "$o")"$'\n'"$mark"$'\n'"$line|same|yes|$(stat -c '%a %U %G' "$o" | sed 's/^[0-9]*/640/')|no" \
		"$(cat "$TT/stdout")|$(cat "$f")|$(tt_same "$f.bak" "$o")|$([[ ! $f -ef $TT/before ]] && echo yes || echo no)|$(stat -c '%a %U %G' "$f")|$(tt_exists "$f.tmp")"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" || rc=$?; echo "rc=$rc"' tt_lib "$STO01_LIB" T_F="$f"
	assert_eq "fstab_rewrite teardown after plant: the file is byte for byte what it was" \
		"rc=0|same" "$(cat "$TT/stdout")|$(tt_same "$f" "$o")"
	{
		cat "$o"
		printf '%s\n' "$mark" 'UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d /mnt/llwl-exam-archive ext4 defaults,nofail 0 2' \
			"#$line" '# notes: /mnt/llwl-exam-archive is the archive disk'
	} >"$f"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" || rc=$?; echo "rc=$rc"' tt_lib "$STO01_LIB" T_F="$f"
	assert_eq "fstab_rewrite teardown after the learner edited the line and kept a commented copy: those go, a comment that only names the directory stays" \
		"rc=0|$(cat "$o")"$'\n''# notes: /mnt/llwl-exam-archive is the archive disk' "$(cat "$TT/stdout")|$(cat "$f")"
	{
		cat "$o"
		printf '%s\n' "$mark" "$line" "#$line" "##$line" "# $line"
	} >"$f"
	cp "$f" "$TT/five"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" || rc=$?; echo "rc=$rc"' tt_lib "$STO01_LIB" T_F="$f"
	assert_eq "fstab_rewrite: five lines that look like the task's are refused, the file unchanged, no temporary file" \
		"rc=1|yes|same|no" "$(cat "$TT/stdout")|$(tt_err_has 'more than it ever writes')|$(tt_same "$f" "$TT/five")|$(tt_exists "$f.tmp")"
	cp "$o" "$f"
	T_CODE=$'rc=0; fstab_rewrite "$T_F" "$T_F.bak" "$T_F.tmp" "$LINE"$\'\\n\'"$LINE" || rc=$?; echo "rc=$rc"' tt_lib "$STO01_LIB" T_F="$f"
	assert_eq "fstab_rewrite: a new file with more lines than expected is refused, the file unchanged" \
		"rc=1|yes|same|no" "$(cat "$TT/stdout")|$(tt_err_has 'not the 4 expected')|$(tt_same "$f" "$o")|$(tt_exists "$f.tmp")"
}

test_net02_strip_share_lines() {
	local f
	tt_new
	f=$TT/exports
	printf '%s\n' '/srv/other 10.0.0.0/8(ro)' '/srv/llwl-exam-share 127.0.0.1(ro)' '  /srv/llwl-exam-share/ *(rw)' \
		'/srv/llwl-exam-share-two 10.0.0.1(ro)' '# /srv/llwl-exam-share was here' >"$f"
	chmod 640 "$f"
	ln "$f" "$TT/before"
	T_CODE=$'EXPORTS_NEW=$T_F.new; rc=0; strip_share_lines "$T_F" || rc=$?; echo "rc=$rc"' tt_lib "$NET02_LIB" T_F="$f"
	assert_eq "strip_share_lines: only the share's lines go (with or without a slash, indented); a longer name and a comment stay" \
		"rc=0|/srv/other 10.0.0.0/8(ro)|/srv/llwl-exam-share-two 10.0.0.1(ro)|# /srv/llwl-exam-share was here" \
		"$(cat "$TT/stdout")|$(tr '\n' '|' <"$f" | sed 's/|$//')"
	assert_eq "strip_share_lines: renamed into place (new inode), same mode, nothing left at EXPORTS_NEW" \
		"yes|1|no" "$([[ ! $f -ef $TT/before ]] && echo yes || echo no)|$(find "$f" -maxdepth 0 -perm 640 | wc -l | tr -d ' ')|$(tt_exists "$f.new")"
	if [[ $(uname -s) == Linux ]]; then
		assert_eq "strip_share_lines: same owner and group" "$(stat -c '%U %G' "$TT/before")" "$(stat -c '%U %G' "$f")"
	else
		skip "strip_share_lines owner check: Linux only (stat -c)"
	fi
	printf '%s\n' $'/srv/llwl-exam-share 127.0.0.1(ro) \\' '    10.0.0.1(ro)' '/srv/other *(ro)' >"$f"
	cp "$f" "$TT/orig"
	T_CODE=$'EXPORTS_NEW=$T_F.new; rc=0; strip_share_lines "$T_F" || rc=$?; echo "rc=$rc"' tt_lib "$NET02_LIB" T_F="$f"
	assert_eq "strip_share_lines: a share line that continues onto the next is refused, the file unchanged" \
		"rc=1|same|no" "$(cat "$TT/stdout")|$(tt_same "$f" "$TT/orig")|$(tt_exists "$f.new")"
	rm "$f"
	ln -s "$TT/orig" "$f"
	T_CODE=$'EXPORTS_NEW=$T_F.new; rc=0; strip_share_lines "$T_F" || rc=$?; echo "rc=$rc"' tt_lib "$NET02_LIB" T_F="$f"
	assert_eq "strip_share_lines: a symlink is refused and its target untouched" \
		"rc=1|yes|$(head -1 "$TT/orig")" "$(cat "$TT/stdout")|$([[ -L $f ]] && echo yes || echo no)|$(head -1 "$TT/orig")"
}

# ---------------------------------------------------------------------------
# Recovering what an exam that never finished left behind (task_recover_stale,
# exam.sh cleanup). A dead session is one whose pid no longer runs.
# ---------------------------------------------------------------------------

# tt_stale_mf DIR PID LINE... -- a session manifest for PID in DIR, mode 600.
tt_stale_mf() {
	local dir=$1 pid=$2
	shift 2
	mkdir -p "$dir"
	printf '%s\n' "$@" >"$dir/session-$pid.manifest"
	chmod 600 "$dir/session-$pid.manifest"
}

# tt_dead_pid -- the pid of a process that has already exited.
tt_dead_pid() {
	local p
	(exit 0) &
	p=$!
	wait "$p" || true
	printf '%s\n' "$p"
}

test_recover_stale_dead_session() {
	local s dpid
	tt_new
	tt_mk_task a
	tt_mk_task b
	s=$TT/llwl-exam-st
	dpid=$(tt_dead_pid)
	mkdir -p "$s/a" "$s/b"
	tt_stale_mf "$s" "$dpid" "a path $s/a" "b path $s/b" "a note x=1"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: a dead session's tasks are torn down newest first, with that manifest" \
		"rc=0|teardown b|teardown a|no|no" \
		"$(grep '^rc=' "$TT/stdout")|$(grep '^teardown' "$TT/log" | tr '\n' '|' | sed 's/|$//')|$(tt_exists "$s/a")|$(tt_exists "$s/b")"
	assert_eq "recover: says what it found, and the manifest and state dir are gone" \
		"yes|no" "$(tt_has "An exam that did not finish (session $dpid) left b a set up; cleaning that up first.")|$(tt_exists "$s")"
}

test_recover_stale_leaves_live_and_own_sessions() {
	local s lpid
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-st
	mkdir -p "$s/a"
	sleep 30 &
	lpid=$!
	tt_stale_mf "$s" "$lpid" "a path $s/a"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: a session whose pid still runs is left alone, with a note" \
		"rc=0|0|yes|yes|yes" \
		"$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$s/a")|$(tt_exists "$s/session-$lpid.manifest")|$(tt_has 'still running')"
	# Root's directory, made unreadable to the user (here, by its owner).
	chmod 300 "$s"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank" RUN_PRIV="$TSTUB/fakepriv"
	chmod 755 "$s"
	assert_eq "recover: a state dir the user cannot read is listed through RUN_PRIV" \
		"rc=0|yes" "$(grep '^rc=' "$TT/stdout")|$(grep -q '^priv find' "$TT/log" && echo yes || echo no)"
	kill "$lpid" 2>/dev/null || true
	wait "$lpid" 2>/dev/null || true
	rm -f "$s/session-$lpid.manifest"
	tt_eval $'printf "a path %s\\n" "$EXAM_STATE_DIR/a" >"$EXAM_STATE_DIR/session-$$.manifest"
chmod 600 "$EXAM_STATE_DIR/session-$$.manifest"
rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: this shell's own session manifest is skipped" \
		"rc=0|0|yes" "$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$s/a")"
}

test_recover_stale_refuses_untrusted_and_unknown() {
	local s dpid
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-st
	dpid=$(tt_dead_pid)
	mkdir -p "$s/a"
	tt_stale_mf "$s" "$dpid" "a path $s/a"
	chmod 660 "$s/session-$dpid.manifest"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: a group-writable manifest is refused, nothing torn down, the file kept, cleanup named" \
		"rc=1|0|yes|yes|yes|yes" \
		"$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$s/a")|$(tt_exists "$s/session-$dpid.manifest")|$(tt_err_has 'writable by group')|$(tt_err_has 'exam/exam.sh cleanup')"
	chmod 600 "$s/session-$dpid.manifest"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank" EXAM_FAKE_EUID=0
	assert_eq "recover: a manifest that is not root's (EXAM_FAKE_EUID=0) is refused and kept" \
		"rc=1|0|yes" "$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_err_has 'not owned by')"
	tt_stale_mf "$s" "$dpid" "zz path $s/zz" "a path $s/a"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: an id the bank does not know: a warning naming the manifest, which is kept" \
		"rc=1|yes|yes|yes" \
		"$(grep '^rc=' "$TT/stdout")|$(tt_err_has "zz")|$(tt_err_has "$s/session-$dpid.manifest")|$(tt_exists "$s/session-$dpid.manifest")"
	tt_stale_mf "$s" "$dpid" "../x path $s/zz"
	: >"$TT/log"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: an id that is not a plain word is refused and the manifest kept" \
		"rc=1|0|yes" "$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$s/session-$dpid.manifest")"
	# A path no task may delete: the teardown refuses it, keeps the line, fails.
	mkdir -p "$TT/outside"
	tt_stale_mf "$s" "$dpid" "a path $TT/outside"
	: >"$TT/log"
	tt_eval $'rc=0; task_recover_stale || rc=$?; echo "rc=$rc"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "recover: a teardown that fails keeps the manifest and says so" \
		"rc=1|1|yes|yes" "$(grep '^rc=' "$TT/stdout")|$(grep -c '^teardown' "$TT/log" || true)|$(tt_exists "$s/session-$dpid.manifest")|$(tt_err_has 'did not finish cleanly')"
}

test_session_start_recovers_stale_first() {
	local s dpid
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-st
	dpid=$(tt_dead_pid)
	mkdir -p "$s/a"
	tt_stale_mf "$s" "$dpid" "a path $s/a"
	tt_eval $'task_session_start; echo "m=$EXAM_MANIFEST"' EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank"
	assert_eq "session start: an earlier dead session is torn down first, then the new manifest is made" \
		"0|teardown a|no|no|yes" \
		"$(tt_rc)|$(tt_log)|$(tt_exists "$s/a")|$(tt_exists "$s/session-$dpid.manifest")|$(tt_exists "$(sed -n 's/^m=//p' "$TT/stdout")")"
}

test_setup_failure_points_at_cleanup() {
	local s lpid
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-st
	printf '\n' >"$TT/in"
	tt_eval "$TT_RUN_A" EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank" T_FAIL_SETUP=a
	assert_eq "setup failing with no leftover manifest: one line, no pointer at cleanup" \
		"rc=3 id=a|yes|no" "$(grep '^rc=' "$TT/stdout")|$(tt_has 'setting up this task failed.')|$(tt_has 'exam/exam.sh cleanup')"
	sleep 30 &
	lpid=$!
	tt_stale_mf "$s" "$lpid" "a path $s/a"
	tt_eval "$TT_RUN_A" EXAM_STATE_DIR="$s" EXAM_BANK="$TT/bank" T_FAIL_SETUP=a
	kill "$lpid" 2>/dev/null || true
	wait "$lpid" 2>/dev/null || true
	assert_eq "setup failing while another session's manifest is there: it points at exam/exam.sh cleanup" \
		"rc=3 id=a|yes" "$(grep '^rc=' "$TT/stdout")|$(tt_has 'run exam/exam.sh cleanup, then start the exam again')"
}

test_run_cleanup_subcommand() {
	local s dpid
	run_exam "" EXAM_FAKE_ROOT=1 cleanup
	assert_eq "exam.sh cleanup as root: refused, exit 1" "1|yes" "$(r_rc)|$(r_err_has 'not with sudo')"
	run_exam "" EXAM_UNAME=Darwin cleanup
	assert_eq "exam.sh cleanup off Linux: refused, exit 2" "2|yes" "$(r_rc)|$(r_err_has 'Linux')"
	run_exam "" cleanup extra
	assert_eq "exam.sh cleanup takes no arguments" "2" "$(r_rc)"
	tt_new
	tt_mk_task a
	s=$TT/llwl-exam-st
	dpid=$(tt_dead_pid)
	mkdir -p "$s/a"
	tt_stale_mf "$s" "$dpid" "a path $s/a"
	run_exam "" EXAM_TASK_LIB="$TASKLIB" EXAM_BANK="$TT/bank" EXAM_STATE_DIR="$s" RUN_PRIV= \
		PATH="$TSTUB:$PATH" TT_LOG="$TT/log" STUB_DB="$TT/db" TASK_COMMON="$TASKCOMMON" cleanup
	assert_eq "exam.sh cleanup: tears down the dead session, exit 0, nothing left" \
		"0|teardown a|yes|no" "$(r_rc)|$(tt_log)|$(r_has "An exam that did not finish (session $dpid) left a set up; cleaning that up first.")|$(tt_exists "$s")"
	run_exam "" EXAM_TASK_LIB="$TASKLIB" EXAM_BANK="$TT/bank" EXAM_STATE_DIR="$s" RUN_PRIV= cleanup
	assert_eq "exam.sh cleanup with nothing to do: exit 0 and says so" "0|yes" "$(r_rc)|$(r_has 'Nothing to clean up: no exam was left unfinished.')"
}

# ---------------------------------------------------------------------------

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
test_lint_topic
test_lint_why
test_lint_written_key
test_lint_orphan_miss
test_lint_empty_miss
test_lint_links_use_curl_stub
test_draw_same_seed_same_draw
test_draw_different_seed_differs
test_draw_fixed_seed_exact_order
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
test_results_path_local_date
test_result_append_columns
test_result_append_rejects
test_seen_and_missed
test_history_empty_or_missing
test_missed_ignores_unknown_ids_in_report
test_report_two_scores_independent
test_report_calibration
test_report_written_unscored
test_run_open_feedback_after_each
test_run_open_feedback_content
test_run_closed_no_feedback_until_end
test_run_live_mc_no_feedback_and_replay_line
test_run_live_task_pass_fail_and_pause
test_run_live_written_verdict
test_run_live_replay_line_quoted
test_run_confidence_then_answer_recorded
test_run_writes_md_summary
test_md_missed_and_discuss_lists
test_run_uppercase_answer
test_run_bad_input_reprompts_then_unanswered
test_run_eof_records_remaining_unanswered
test_run_eof_task_consistent
test_run_sigint_writes_partial_results_exit_130
test_run_sigint_ends_task_session_once
test_run_refuses_root
test_run_task_skipped_without_linux_or_pkg
test_run_task_result_mapping
test_run_task_without_runtime_stub
test_run_warns_on_untested_os
test_run_empty_pool_exit_2
test_run_defaults_per_mode
test_run_default_seed_is_printed
test_run_validation_errors
test_run_help
test_run_missed_empty_history
test_run_missed_replays_history
test_review_replays_misses_with_misconception
test_review_written_asked_discuss
test_review_bad_file
test_review_no_bank
test_review_none_missed
test_path_allowed_inside_and_prefix
test_path_allowed_rejects_dotdot_and_outside
test_manifest_add_lines_and_rejects
test_teardown_standard_removes_allowed_entries
test_teardown_standard_refuses_tampered_manifest
test_teardown_standard_leaves_other_tasks_alone
test_teardown_standard_rewrites_manifest_atomically
test_teardown_standard_never_deletes_through_a_mount
test_teardown_standard_findmnt_unavailable_refuses
test_teardown_standard_symlinks
test_teardown_standard_tolerates_what_is_gone
test_teardown_standard_user_home_gate
test_teardown_standard_cleans_up_when_empty
test_manifest_has_and_claim
test_note_get
test_task_record_get
test_teardown_standard_stops_unit_whose_file_is_gone
test_teardown_standard_removes_boot_links_of_its_units
test_task_refuse_unowned
test_task_refuse_nondir
test_task_replant_unit
test_mountinfo_rows
test_task_docker_state
test_task_docker_pick
test_task_docker_need_image
test_task_docker_timeout
test_task_docker_remove
test_task_docker_report_images
test_session_end_survives_a_closed_stdout
test_session_start_creates_private_manifest
test_task_run_status_mapping
test_task_run_setup_failure_and_teardown
test_task_run_refuses_to_run_check_as_root
test_task_run_privilege_only_for_setup_and_teardown
test_session_end_reverse_twice_and_failed_setup
test_run_closed_mode_exports_task_quiet
test_run_sigint_while_check_is_running
test_teardown_standard_user_home_gate_symlinks_and_slashes
test_manifest_ownership_and_mode_checked
test_session_start_refuses_untrusted_existing_manifest
test_non_ascii_paths_refused
test_run_int_during_final_teardown_is_ignored
test_state_dir_floor
test_net02_config_scan
test_net02_nfs_active_units
test_net02_strip_share_lines
test_sto01_fstab_is_ours
test_sto01_fstab_rewrite_refusals
test_sto01_fstab_rewrite_linux
test_run_task_finish_after_verdict
test_task_finish_tears_down_now
test_recover_stale_dead_session
test_recover_stale_leaves_live_and_own_sessions
test_recover_stale_refuses_untrusted_and_unknown
test_session_start_recovers_stale_first
test_setup_failure_points_at_cleanup
test_run_cleanup_subcommand

if finish; then exit 0; else exit 1; fi
