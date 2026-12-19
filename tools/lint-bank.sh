#!/usr/bin/env bash
#
# tools/lint-bank.sh -- check every question in the bank for mistakes.
#
#     tools/lint-bank.sh [--check-links] [BANKDIR]
#
# BANKDIR defaults to exam/bank. Prints one "LINT <path>: <message>" line per
# problem and exits 1 if there were any, 0 if the bank is clean (2 on bad usage).
#
# With --check-links each http(s) link is fetched with a HEAD request. That is
# the only thing here that touches the network, and it is off by default. Set
# LINT_CURL to use a different curl (the tests use a stub). "man name(N)" links
# are only checked for shape, never fetched.
#
# Runs on macOS's bash 3.2 as well as Ubuntu's.

set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../exam/lib/exam-common.sh
source "$HERE/../exam/lib/exam-common.sh"

PROBLEMS=0
SEEN_IDS=$'\n'      # newline-separated list of "id<TAB>path", for duplicate ids
CHECK_LINKS=no

usage() {
	printf 'usage: %s [--check-links] [BANKDIR]\n' "$(basename "$0")" >&2
	exit 2
}

# problem PATH MESSAGE -- report one problem.
problem() {
	PROBLEMS=$((PROBLEMS + 1))
	printf 'LINT %s: %s\n' "$1" "$2"
}

# valid_modes VALUE -- true if VALUE is a comma list of open, closed and live,
# with no empty items and no repeats. Spaces are not allowed: a runner splitting
# on commas would not trim them.
valid_modes() {
	[[ -n $1 ]] || return 1
	printf '%s\n' "$1" | awk -F, '
		{
			for (i = 1; i <= NF; i++) {
				if ($i != "open" && $i != "closed" && $i != "live") bad = 1
				if (seen[$i]++) bad = 1
			}
		}
		END { exit bad }
	'
}

# key_names KEYFILE -- the key of every "key: value" line, one per line.
key_names() {
	awk '
		{ sub(/\r$/, "") }
		{
			i = index($0, ":")
			if (i == 0) next
			key = substr($0, 1, i - 1)
			gsub(/^[ \t]+|[ \t]+$/, "", key)
			print key
		}
	' "$1"
}

# lint_why Q KEY -- mc and task keys must explain the answer.
lint_why() {
	[[ -f $2 ]] || return 0
	[[ -n $(key_field "$2" why) ]] || problem "$1" "missing why"
}

# lint_mc Q KEY -- the multiple-choice rules.
lint_mc() {
	local q=$1 key=$2 choices count letters answer letter name names
	choices=$(q_choices "$q")
	count=0
	letters=
	if [[ -n $choices ]]; then
		count=$(printf '%s\n' "$choices" | wc -l | tr -d ' ')
		letters=$(printf '%s\n' "$choices" | cut -c1)
	fi
	((count == 4)) || problem "$q" "mc has $count choices, want 4"
	[[ -f $key ]] || return 0

	answer=$(key_field "$key" answer)
	if [[ -z $answer ]]; then
		problem "$q" "missing answer"
	elif ! grep -Fxq -- "$answer" <<<"$letters"; then
		problem "$q" "answer '$answer' is not one of the choices"
	fi
	names=$(key_names "$key")
	for letter in $letters; do
		[[ $letter == "$answer" ]] && continue
		if ! grep -Fxq -- "miss-$letter" <<<"$names"; then
			problem "$q" "missing miss-$letter"
		elif [[ -z $(key_field "$key" "miss-$letter") ]]; then
			problem "$q" "miss-$letter has no text"
		fi
	done
	# A miss- line the choices cannot explain: a letter that is not a choice,
	# or the answer letter, which has nothing to be mistaken about.
	while IFS= read -r name; do
		[[ $name == miss-* ]] || continue
		letter=${name#miss-}
		if [[ $letter == "$answer" ]]; then
			problem "$q" "$name is for the answer letter"
		elif ! grep -Fxq -- "$letter" <<<"$letters"; then
			problem "$q" "$name is not a choice"
		fi
	done <<<"$names"
	lint_why "$q" "$key"
}

# lint_written Q KEY -- a written key needs a model answer and follow-ups.
lint_written() {
	local q=$1 key=$2 items
	[[ -f $key ]] || return 0
	[[ -n $(key_field "$key" model) ]] || problem "$q" "written question has no model"
	# follow-up is one line, items separated by ' | '; empty items do not count.
	items=$(key_field "$key" follow-up | awk '
		{
			n = split($0, part, / [|] /)
			for (i = 1; i <= n; i++) {
				gsub(/^[ \t|]+|[ \t|]+$/, "", part[i])
				if (part[i] != "") print part[i]
			}
		}
	')
	[[ -n $items ]] || problem "$q" "written question has no follow-up"
}

# lint_task Q -- the task rules: minutes, and the four scripts in the .d dir.
lint_task() {
	local q=$1 minutes dir script positive='^[1-9][0-9]*$'
	minutes=$(q_field "$q" minutes)
	if [[ -z $minutes ]]; then
		problem "$q" "task has no minutes"
	elif ! [[ $minutes =~ $positive ]]; then
		problem "$q" "invalid minutes '$minutes'"
	fi

	dir=$(task_dir "$q")
	if [[ ! -d $dir ]]; then
		problem "$q" "task directory $(basename "$dir") is missing"
		return 0
	fi
	for script in setup.sh check.sh solve.sh teardown.sh; do
		[[ -f $dir/$script ]] || problem "$q" "task directory is missing $script"
	done
}

# lint_links Q -- links must be present, each http(s) or "man name(N)".
lint_links() {
	local q=$1 links link url_re='^https?://[^[:space:]]+$'
	local man_re='^man [A-Za-z0-9_.-]+\([1-9]\)$'
	links=$(q_links "$q")
	if [[ -z $links ]]; then
		problem "$q" "empty links"
		return 0
	fi
	while IFS= read -r link; do
		if [[ $link =~ $url_re ]]; then
			if [[ $CHECK_LINKS == yes ]] &&
				! "${LINT_CURL:-curl}" --head --silent --fail --location --max-time 10 "$link" >/dev/null 2>&1; then
				problem "$q" "unreachable link $link"
			fi
		elif ! [[ $link =~ $man_re ]]; then
			problem "$q" "invalid link '$link'"
		fi
	done <<<"$links"
}

# lint_question Q -- every rule for one .q file.
lint_question() {
	local q=$1 id type scope difficulty modes key first topic dir

	# The same separator test q_field uses, so the two cannot disagree.
	if [[ -z $(awk '{ sub(/\r$/, "") } /^---[ \t]*$/ { print "y"; exit }' "$q") ]]; then
		problem "$q" "no --- separator line"
		return 0
	fi

	key=$(key_path "$q")
	[[ -f $key ]] || problem "$q" "missing .key file"

	id=$(q_field "$q" id)
	if [[ -z $id ]]; then
		problem "$q" "missing id"
	else
		[[ $id == "$(basename "$q" .q)" ]] || problem "$q" "id '$id' does not match filename '$(basename "$q" .q)'"
		first=$(printf '%s' "$SEEN_IDS" | awk -F'\t' -v want="$id" '$1 == want { print $2; exit }')
		if [[ -n $first ]]; then
			problem "$q" "duplicate id '$id' (also in $first)"
		else
			SEEN_IDS="$SEEN_IDS$id"$'\t'"$q"$'\n'
		fi
	fi

	topic=$(q_field "$q" topic)
	dir=$(basename "$(dirname "$q")")
	if [[ -z $topic ]]; then
		problem "$q" "missing topic"
	elif [[ $topic != "$dir" ]]; then
		problem "$q" "topic '$topic' does not match directory '$dir'"
	fi

	type=$(q_field "$q" type)
	case $type in
		mc | task | written) ;;
		'') problem "$q" "missing type" ;;
		*) problem "$q" "invalid type '$type'" ;;
	esac

	scope=$(q_field "$q" scope)
	case $scope in
		taught | new) ;;
		'') problem "$q" "missing scope" ;;
		*) problem "$q" "invalid scope '$scope'" ;;
	esac

	difficulty=$(q_field "$q" difficulty)
	case $difficulty in
		1 | 2 | 3) ;;
		'') problem "$q" "missing difficulty" ;;
		*) problem "$q" "invalid difficulty '$difficulty'" ;;
	esac

	modes=$(q_field "$q" modes)
	if [[ -z $modes ]]; then
		problem "$q" "missing modes"
	elif ! valid_modes "$modes"; then
		problem "$q" "invalid modes '$modes'"
	elif [[ $type == written && $modes != live ]]; then
		problem "$q" "written question must list modes 'live' only"
	fi

	case $type in
		mc) lint_mc "$q" "$key" ;;
		task)
			lint_task "$q"
			lint_why "$q" "$key"
			;;
		written) lint_written "$q" "$key" ;;
	esac

	lint_links "$q"
}

main() {
	local bank=$HERE/../exam/bank q count=0

	while (($# > 0)); do
		case $1 in
			--check-links) CHECK_LINKS=yes ;;
			-h | --help) usage ;;
			-*) usage ;;
			*) bank=$1 ;;
		esac
		shift
	done

	if [[ ! -d $bank ]]; then
		printf 'lint-bank: not a directory: %s\n' "$bank" >&2
		exit 2
	fi

	# Read the sorted list into a here-doc rather than a pipe, so problem()
	# updates the counters in this shell and not in a subshell.
	local list
	list=$(bank_questions "$bank")
	if [[ -z $list ]]; then
		problem "$bank" "no questions found"
	else
		while IFS= read -r q; do
			count=$((count + 1))
			lint_question "$q"
		done <<<"$list"
	fi

	if ((PROBLEMS == 0)); then
		printf 'lint-bank: %d questions, no problems\n' "$count" >&2
		exit 0
	fi
	printf 'lint-bank: %d questions, %d problems\n' "$count" "$PROBLEMS" >&2
	exit 1
}

main "$@"
