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

# ---------------------------------------------------------------------------
# Selection
#
# draw_questions reads its settings from the environment:
#
#   required  EXAM_BANK EXAM_RESULTS EXAM_MODE EXAM_COUNT EXAM_TASK_CAP EXAM_SEED
#   optional  EXAM_TOPICS EXAM_SCOPE EXAM_DIFFICULTY EXAM_TYPES  (EXAM_TOPICS and
#             EXAM_TYPES are comma lists), EXAM_MISSED=1 (draw from misses)
#
# It prints the chosen .q paths, one per line, in draw order, and puts every
# note on stderr. It returns 2, with a message, when nothing matches. It uses
# return, not exit, so a caller or a test can run it in the same shell.
#
# The history helpers may exit non-zero on an empty history (a grep with no
# match); that is an empty history, so their status is ignored.
#
# Task 4 supplies seen_ids RESULTSDIR (one question id per line) and
# missed_ids RESULTSDIR (id<TAB>miss count per line); they are only called
# when the results directory exists.
# ---------------------------------------------------------------------------

# pkg_installed PKG -- is the Debian package installed? False off Linux, and
# false where there is no dpkg-query. Tests override this.
pkg_installed() {
	[[ $(uname -s) == Linux ]] || return 1
	command -v dpkg-query >/dev/null 2>&1 || return 1
	[[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == *"install ok installed"* ]]
}

# q_in_list VALUE LIST -- is VALUE one of the comma-separated items in LIST?
q_in_list() {
	[[ -n $1 ]] || return 1
	case ",${2// /}," in
	*",$1,"*) return 0 ;;
	esac
	return 1
}

# q_eligible FILE -- does the question pass the mode and the optional filters?
q_eligible() {
	local file=$1
	q_in_list "$EXAM_MODE" "$(q_field "$file" modes)" || return 1
	if [[ -n ${EXAM_TOPICS:-} ]]; then
		q_in_list "$(q_field "$file" topic)" "$EXAM_TOPICS" || return 1
	fi
	if [[ -n ${EXAM_SCOPE:-} ]]; then
		[[ $(q_field "$file" scope) == "$EXAM_SCOPE" ]] || return 1
	fi
	if [[ -n ${EXAM_DIFFICULTY:-} ]]; then
		[[ $(q_field "$file" difficulty) == "$EXAM_DIFFICULTY" ]] || return 1
	fi
	if [[ -n ${EXAM_TYPES:-} ]]; then
		q_in_list "$(q_field "$file" type)" "$EXAM_TYPES" || return 1
	fi
	return 0
}

# task_missing_pkg Q -- print the first package in the task's requires.txt that
# is not installed. Prints nothing when the task is available. Blank lines and
# # comments in requires.txt are ignored.
task_missing_pkg() {
	local req pkg
	req=$(task_dir "$1")/requires.txt
	[[ -f $req ]] || return 0
	while IFS= read -r pkg; do
		[[ -n $pkg ]] || continue
		if ! pkg_installed "$pkg"; then
			printf '%s\n' "$pkg"
			return 0
		fi
	done <<<"$(awk '
		{ sub(/\r$/, ""); sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
		$0 != "" { print }
	' "$req")"
	return 0
}

# shuffle_lines -- stdin lines in a random order fixed by EXAM_SEED. The
# random number is printed with %.9f so sort -n never meets an exponent.
shuffle_lines() {
	LC_ALL=C awk -v s="$EXAM_SEED" 'BEGIN { srand(s) } { printf "%.9f\t%s\n", rand(), $0 }' |
		LC_ALL=C sort -n | cut -f2-
}

# q_id FILE -- the question id: the file name without .q.
q_id() {
	local name=${1##*/}
	printf '%s\n' "${name%.q}"
}

# draw_questions -- see the block comment above.
draw_questions() {
	local tab=$'\t' pool="" file missing results_ok=no
	local ordered chosen="" path n=0 tasks=0

	if [[ -n ${EXAM_RESULTS:-} && -d ${EXAM_RESULTS} ]]; then
		results_ok=yes
	fi

	# Filter first: mode, tags, and (for tasks) whether the packages are there.
	while IFS= read -r file; do
		[[ -n $file ]] || continue
		q_eligible "$file" || continue
		if [[ $(q_field "$file" type) == task ]]; then
			missing=$(task_missing_pkg "$file")
			if [[ -n $missing ]]; then
				printf 'skipped (needs %s): %s\n' "$missing" "$(q_id "$file")" >&2
				continue
			fi
		fi
		pool+=$file$'\n'
	done <<<"$(bank_questions "$EXAM_BANK" || true)"

	if [[ ${EXAM_MISSED:-} == 1 ]]; then
		local missed="" ranked="" qid count
		if [[ $results_ok == yes ]]; then
			missed=$(missed_ids "$EXAM_RESULTS") || true
		fi
		if [[ -z $missed ]]; then
			echo "nothing missed yet" >&2
			return 2
		fi
		# One line per id, the first count wins; ids the pool lacks are dropped.
		while IFS="$tab" read -r qid count; do
			[[ -n $qid ]] || continue
			path=$(awk -v q="$qid" '
				{ name = $0; sub(/.*\//, "", name); sub(/\.q$/, "", name) }
				name == q { print; exit }
			' <<<"$pool")
			[[ -n $path ]] || continue
			ranked+=${count:-1}$tab$path$'\n'
		done <<<"$(awk -F'\t' '!seen[$1]++' <<<"$missed")"
		if [[ -z $ranked ]]; then
			echo "no missed questions match the filters" >&2
			return 2
		fi
		# Most missed first; equal counts in seeded random order.
		ordered=$(printf '%s' "$ranked" | LC_ALL=C sort -t "$tab" -k2,2 |
			LC_ALL=C awk -F'\t' -v s="$EXAM_SEED" '
				BEGIN { srand(s) }
				{ printf "%s\t%.9f\t%s\n", $1, rand(), $2 }
			' | LC_ALL=C sort -t "$tab" -k1,1nr -k2,2n | cut -f3)
	else
		if [[ -z $pool ]]; then
			echo "no questions match" >&2
			return 2
		fi
		if [[ $EXAM_MODE == live ]]; then
			# Unseen first; the seen ones only fill what is left.
			local seen_list="" unseen="" seenpool=""
			if [[ $results_ok == yes ]]; then
				seen_list=$(seen_ids "$EXAM_RESULTS") || true
			fi
			while IFS= read -r file; do
				[[ -n $file ]] || continue
				if grep -Fxq -- "$(q_id "$file")" <<<"$seen_list"; then
					seenpool+=$file$'\n'
				else
					unseen+=$file$'\n'
				fi
			done <<<"$pool"
			ordered=$(
				printf '%s' "$unseen" | shuffle_lines
				printf '%s' "$seenpool" | shuffle_lines
			)
		else
			ordered=$(printf '%s' "$pool" | shuffle_lines)
		fi
	fi

	# Walk the shuffled list: stop at the count, skip tasks past the cap.
	while IFS= read -r path; do
		[[ -n $path ]] || continue
		((n < EXAM_COUNT)) || break
		if [[ $(q_field "$path" type) == task ]]; then
			((tasks < EXAM_TASK_CAP)) || continue
			tasks=$((tasks + 1))
		fi
		chosen+=$path$'\n'
		n=$((n + 1))
	done <<<"$ordered"

	if ((n == 0)); then
		echo "no questions match" >&2
		return 2
	fi
	if ((n < EXAM_COUNT)); then
		printf 'drew %d of %d requested\n' "$n" "$EXAM_COUNT" >&2
	fi
	printf '%s' "$chosen"
}

# estimate_minutes Q... -- minutes for the given .q files: 1 per multiple
# choice, 2 per written question, a task's own minutes value.
estimate_minutes() {
	local file total=0 mins
	for file in "$@"; do
		case $(q_field "$file" type) in
		task)
			mins=$(q_field "$file" minutes)
			total=$((total + ${mins:-0}))
			;;
		written) total=$((total + 2)) ;;
		*) total=$((total + 1)) ;;
		esac
	done
	printf '%d\n' "$total"
}
