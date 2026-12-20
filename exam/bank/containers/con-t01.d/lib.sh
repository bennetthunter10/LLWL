# shellcheck shell=bash
#
# Names and probes for exam task con-t01. Source this file, don't execute it.
# Setup, teardown and the checker agree on the names here.
#
# The record file holds three facts about the plant, written by setup as root
# and read by the checker as the learner (the directory and the file are
# world-readable; the learner can read the answer and must still build the image,
# because the checker looks at what the image is, not at what it prints):
#
#   token       the string the program prints, different every plant
#   nonce       a build id the Dockerfile stamps into the image as a label, so an
#               image left over from an earlier plant is not this plant's
#   app_sha256  the hash of the program, so a replacement is told from the real one

# shellcheck source=../../../lib/task-docker.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../../../lib/task-docker.sh"

STATE=${EXAM_STATE_DIR:-/var/lib/llwl-exam}
TASKDIR=$STATE/con-t01
BUILD=$TASKDIR/build
RECORD=$TASKDIR/record

LABEL=llwl.exam=con-t01
NONCE_LABEL=llwl.exam.nonce
BASE_IMAGE=alpine:3
# Where the program sits in the image and what the image runs by default.
APP=/app/hello.sh

# record_get KEY -- print the value of KEY from the record file, or fail. Parsed
# line by line as text, never sourced: the file is a file on disk.
record_get() {
	local line
	[[ -r $RECORD ]] || return 1
	while IFS= read -r line || [[ -n $line ]]; do
		if [[ $line == "$1="* ]]; then
			printf '%s\n' "${line#*=}"
			return 0
		fi
	done <"$RECORD"
	return 1
}

# plant_context TOKEN NONCE -- write the two files of the build context into
# $BUILD (which must exist): the program, which prints one line carrying TOKEN,
# and the Dockerfile, which stamps NONCE into the image as a label and has the one
# defect, Hello.sh for the file's real name hello.sh. One place, so what setup
# plants and what the solution and the notes say are the same words.
plant_context() {
	printf '#!/bin/sh\necho "llwl-exam-ok:%s"\n' "$1" >"$BUILD/hello.sh"
	chmod 0755 -- "$BUILD/hello.sh"
	cat >"$BUILD/Dockerfile" <<DOCKERFILE
# The greeter image: one small program, run by default.
FROM $BASE_IMAGE
LABEL $LABEL
LABEL $NONCE_LABEL=$2
COPY Hello.sh $APP
RUN chmod 0755 $APP
CMD ["$APP"]
DOCKERFILE
	chmod 0644 -- "$BUILD/Dockerfile"
}
