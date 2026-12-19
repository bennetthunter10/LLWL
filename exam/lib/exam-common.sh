# shellcheck shell=bash
#
# Shared helpers for the exam runner. Source this file, don't execute it:
#
#     source "$(dirname "$0")/lib/exam-common.sh"
#
# It sources exercises/lib/common.sh for the output helpers (pass, fail, finish).
#
# This file has to run on macOS's bash 3.2 as well as on Ubuntu, so it sticks
# to awk, sed, grep, sort and find with flags both the BSD and GNU versions
# accept. No associative arrays, no mapfile, no ${var,,}.

EXAM_LIB_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../exercises/lib/common.sh
source "$EXAM_LIB_DIR/../../exercises/lib/common.sh"

# ---------------------------------------------------------------------------
# Question files (.q)
#
# A .q file is a header of "key: value" lines, then a line holding only ---,
# then the prompt and (for multiple choice) the choices a) to e).
#
# A header value is everything after the FIRST colon, trimmed. That is what
# lets a links line hold https:// and ' | ' without being cut up. Carriage
# returns are dropped so a file saved with Windows line endings reads the same.
# The parser does not strip # comments: real files carry none.
# ---------------------------------------------------------------------------

# q_field FILE KEY -- value of a header key, or nothing if it is absent.
q_field() {
	awk -v want="$2" '
		{ sub(/\r$/, "") }
		/^---[ \t]*$/ { exit }
		{
			i = index($0, ":")
			if (i == 0) next
			key = substr($0, 1, i - 1)
			gsub(/^[ \t]+|[ \t]+$/, "", key)
			if (key != want) next
			val = substr($0, i + 1)
			gsub(/^[ \t]+|[ \t]+$/, "", val)
			print val
			exit
		}
	' "$1"
}

# q_body FILE -- every line after the header, carriage returns removed.
q_body() {
	awk '
		{ sub(/\r$/, "") }
		seen { print; next }
		/^---[ \t]*$/ { seen = 1 }
	' "$1"
}

# q_text FILE -- the prompt: the body minus the choice lines.
q_text() {
	q_body "$1" | grep -v '^[a-e]) ' || true
}

# q_choices FILE -- the choice lines, letter prefix kept.
q_choices() {
	q_body "$1" | grep '^[a-e]) ' || true
}

# q_links FILE -- one link per line. The links field is split on ' | '.
q_links() {
	q_field "$1" links | awk '
		{
			n = split($0, part, / [|] /)
			for (i = 1; i <= n; i++) {
				gsub(/^[ \t]+|[ \t]+$/, "", part[i])
				if (part[i] != "") print part[i]
			}
		}
	'
}

# key_path Q -- the .key file beside a .q file. task_dir Q -- the .d directory.
key_path() { printf '%s.key\n' "${1%.q}"; }
task_dir() { printf '%s.d\n' "${1%.q}"; }

# key_field KEYFILE KEY -- value of a key (answer, why, miss-a, model,
# follow-up), split on the first colon and trimmed, like q_field. A .key file
# is all header, so there is no --- to stop at.
key_field() {
	awk -v want="$2" '
		{ sub(/\r$/, "") }
		{
			i = index($0, ":")
			if (i == 0) next
			key = substr($0, 1, i - 1)
			gsub(/^[ \t]+|[ \t]+$/, "", key)
			if (key != want) next
			val = substr($0, i + 1)
			gsub(/^[ \t]+|[ \t]+$/, "", val)
			print val
			exit
		}
	' "$1"
}

# bank_questions BANKDIR -- every .q path under the bank, sorted. Task
# directories (*.d) hold scripts, never questions, so they are skipped.
bank_questions() {
	find "$1" -name '*.d' -prune -o -type f -name '*.q' -print | LC_ALL=C sort
}
