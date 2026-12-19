#!/usr/bin/env bash
#
# tools/test-exam.sh -- tests for exam/lib/exam-common.sh and tools/lint-bank.sh.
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

if finish; then exit 0; else exit 1; fi
