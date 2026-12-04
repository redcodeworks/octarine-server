#!/usr/bin/env bash
# Run a command up to RETRY_TRIES (3) times with a growing pause (RETRY_DELAY seconds times the try number, default 5), for calls to the
# network (registries, cosign's lookups) that fail for a moment. A permanent failure (a bad signature, a missing tag) runs out the tries
# and fails with the command's own status. Not for commands that must not run twice.
# Usage: retry.sh command [args...]
set -uo pipefail

tries=${RETRY_TRIES:-3}
delay=${RETRY_DELAY:-5}
(($# > 0)) || {
	echo "usage: retry.sh command [args...]" >&2
	exit 2
}

for ((i = 1; i <= tries; i++)); do
	"$@" && exit 0
	rc=$?
	((i < tries)) && {
		echo "retry.sh: '$1' failed (exit ${rc}), try ${i} of ${tries}; again in $((delay * i)) s" >&2
		sleep $((delay * i))
	}
done
echo "retry.sh: '$1' failed ${tries} times (exit ${rc})" >&2
exit "${rc}"
