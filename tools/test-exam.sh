#!/usr/bin/env bash
#
# tools/test-exam.sh -- unit tests for exam/lib/exam-common.sh.
#
#     tools/test-exam.sh
#
# Runs anywhere bash does, the Mac included (bash 3.2): the exam library avoids
# associative arrays, mapfile, GNU-only flags and the rest. It works on the
# small fixture bank in tools/fixtures/exam-bank and touches nothing outside
# its own temporary files.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../exam/lib/exam-common.sh
source "$HERE/../exam/lib/exam-common.sh"

BANK=$HERE/fixtures/exam-bank
CRLF_Q=$BANK/alpha/fx-mc-1.q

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
	local out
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

test_q_field_first_colon
test_q_field_crlf
test_q_field_ignores_body
test_q_choices_and_text
test_q_links_split
test_key_field_miss
test_bank_questions_sorted_ignores_d_dirs

if finish; then exit 0; else exit 1; fi
