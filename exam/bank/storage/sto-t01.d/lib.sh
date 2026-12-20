# shellcheck shell=bash
#
# Helpers for exam task sto-t01. Source this file, don't execute it. Setup,
# teardown and the checker agree on what the planted line is, and setup and
# teardown share the one function that is allowed to change /etc/fstab.
#
# /etc/fstab is read at every boot, by every other mount on the machine. A
# mistake in it is the difference between a machine that boots and one that
# does not, so there is exactly one way this task changes it: fstab_rewrite
# builds the whole new file beside the real one, proves the only differences
# are lines of this task's, and renames it into place. There is no sed -i, and
# nothing here matches by pattern a line that is not recognisably the task's.

MNT=/mnt/llwl-exam-archive
# A UUID no disk will ever carry. The hex is arbitrary; it only has to be a
# well-formed UUID so that every tool treats the line as a real entry.
UUID=4c0ffee0-1111-4a2b-8c3d-5e6f7a8b9c0d
DEVSPEC=UUID=$UUID
FSTYPE=ext4
MARKER='# llwl-exam sto-t01: archive disk, listed before the disk is installed'
LINE="$DEVSPEC $MNT $FSTYPE defaults 0 2"

# fstab_is_ours LINE -- is LINE one of this task's, whatever the learner has
# done to it since? Four kinds, and nothing else:
#   * the marker comment, or the planted line, exactly (full-line match);
#   * a live entry whose mount point (second field) is MNT. The learner is told
#     to keep the mount point, and the name is in the llwl-exam-* space that
#     nobody else uses, so a line for it is the task's however its options or
#     device were edited;
#   * a live entry whose device is the planted UUID. That UUID belongs to no
#     disk (setup refuses to run where one exists), so a line naming it is the
#     task's even if the mount point was changed;
#   * the same entry commented out ("#UUID=... /mnt/llwl-exam-archive ..."),
#     recognised only while it still names the planted device, so an unrelated
#     comment that happens to mention the directory is never taken.
fstab_is_ours() {
	local line=$1 body
	local -a f
	[[ $line == "$MARKER" || $line == "$LINE" ]] && return 0
	body=${line#"${line%%[![:space:]]*}"}
	if [[ $body == '#'* ]]; then
		while [[ $body == '#'* ]]; do
			body=${body#'#'}
			body=${body#"${body%%[![:space:]]*}"}
		done
		read -ra f <<<"$body"
		[[ ${f[0]:-} == "$DEVSPEC" ]]
		return
	fi
	read -ra f <<<"$body"
	[[ ${f[1]:-} == "$MNT" || ${f[0]:-} == "$DEVSPEC" ]]
}

# fstab_live_entries FILE -- every uncommented entry in FILE whose mount point
# is MNT, one per line.
fstab_live_entries() {
	local line body
	local -a f
	while IFS= read -r line || [[ -n $line ]]; do
		body=${line#"${line%%[![:space:]]*}"}
		[[ -n $body && $body != '#'* ]] || continue
		read -ra f <<<"$body"
		[[ ${f[1]:-} == "$MNT" ]] && printf '%s\n' "$line"
	done <"$1"
	return 0
}

# fstab_parse_errors FILE -- how many lines of FILE findmnt cannot parse.
fstab_parse_errors() {
	local out
	out=$(findmnt --verify --tab-file "$1" 2>&1 || true)
	grep -c 'parse error at line' <<<"$out" || true
}

# fstab_foreign_unparsable FILE -- print every line of FILE that findmnt cannot
# parse and that is not one of this task's, and return 0 if there is any. A
# learner who botched the planted line (dropped a field, say) has made the file
# harder to read, but that is the task's line and the task may replace it; a
# line that is broken and not ours is somebody else's problem, and a reason not
# to rewrite the file at all.
fstab_foreign_unparsable() {
	local out n line found=1
	out=$(findmnt --verify --tab-file "$1" 2>&1 || true)
	while IFS= read -r n; do
		[[ -n $n ]] || continue
		line=$(sed -n "${n}p" -- "$1")
		if ! fstab_is_ours "$line"; then
			printf '%s\n' "$line"
			found=0
		fi
	done < <(sed -n 's/.*parse error at line \([0-9][0-9]*\) .*/\1/p' <<<"$out")
	return $found
}

# fstab_rewrite FILE BACKUP TMP [LINE...] -- replace FILE with a copy that has
# none of this task's lines and then LINE... appended. Returns 0 only when the
# new file is in place. Every refusal leaves FILE exactly as it was.
#
#   BACKUP  a copy of FILE as it was just before the swap (made with cp -p);
#   TMP     where the new file is built. It must be on the same filesystem as
#           FILE, because the last step is rename(2), which is atomic: a reader
#           sees the old file or the new one, never half of one.
#
# Refused: FILE not a plain file (a symlink would be replaced, not edited);
# FILE not ending in a newline (appending would be wrong and removing would not
# give the original back byte for byte); more than four lines recognised as the
# task's (something is off, and a rewrite that drops many lines is not one to
# trust); a new file whose differences from the old one are anything other than
# task lines; a new file with a different number of lines than expected; and one
# findmnt can parse less of than the old one.
fstab_rewrite() {
	local file=$1 backup=$2 tmp=$3 line removed=0 n_old n_new want diffline
	local old_errors new_errors
	shift 3
	if [[ ! -f $file || -L $file ]]; then
		warn "$file is not a plain file; not touching it."
		return 1
	fi
	if [[ -s $file && -n $(tail -c 1 -- "$file") ]]; then
		warn "$file does not end with a newline; not touching it."
		return 1
	fi
	rm -f -- "$tmp"
	(umask 077 && : >"$tmp") || return 1
	# Same owner and mode as the file it replaces.
	chown --reference="$file" -- "$tmp" || {
		rm -f -- "$tmp"
		return 1
	}
	chmod --reference="$file" -- "$tmp" || {
		rm -f -- "$tmp"
		return 1
	}
	{
		while IFS= read -r line || [[ -n $line ]]; do
			if fstab_is_ours "$line"; then
				removed=$((removed + 1))
				continue
			fi
			printf '%s\n' "$line"
		done <"$file"
		for line in "$@"; do
			printf '%s\n' "$line"
		done
	} >"$tmp"
	if ((removed > 4)); then
		warn "$removed lines of $file look like this task's; that is more than it ever writes, so nothing was changed."
		rm -f -- "$tmp"
		return 1
	fi
	# The proof. Whatever differs between old and new must be a task line, and
	# the line counts must add up.
	n_old=$(wc -l <"$file")
	n_new=$(wc -l <"$tmp")
	want=$((n_old - removed + $#))
	if ((n_new != want)); then
		warn "the new $file would have $n_new lines, not the $want expected; nothing was changed."
		rm -f -- "$tmp"
		return 1
	fi
	while IFS= read -r diffline; do
		[[ -n $diffline ]] || continue
		if ! fstab_is_ours "${diffline#?}"; then
			warn "the new $file would change a line that is not this task's (${diffline#?}); nothing was changed."
			rm -f -- "$tmp"
			return 1
		fi
	done < <(diff --unchanged-line-format='' --old-line-format='-%L' --new-line-format='+%L' "$file" "$tmp" || true)
	old_errors=$(fstab_parse_errors "$file")
	new_errors=$(fstab_parse_errors "$tmp")
	if ((new_errors > old_errors)); then
		warn "findmnt cannot parse the new $file as well as the old one ($new_errors lines it cannot read, against $old_errors); nothing was changed."
		rm -f -- "$tmp"
		return 1
	fi
	cp -p -- "$file" "$backup" || {
		rm -f -- "$tmp"
		return 1
	}
	if ! mv -f -- "$tmp" "$file"; then
		rm -f -- "$tmp"
		return 1
	fi
}

# fstab_has_ours FILE -- 0 if any line of FILE is one of this task's (fstab_is_ours),
# so that a teardown does not rewrite a file with nothing to take out of it.
fstab_has_ours() {
	local line
	while IFS= read -r line || [[ -n $line ]]; do
		if fstab_is_ours "$line"; then return 0; fi
	done <"$1"
	return 1
}
