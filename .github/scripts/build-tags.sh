#!/usr/bin/env bash
# Print the tags of one build as two lines, `immutable=<tags>` and `moving=<tags>` (space separated).
# Usage: build-tags.sh <testing|latest>      Overrides for tests: VERSION_DATE, VERSION_SHA (see image-version.sh)
#
# The immutable tags are pushed first and signed. The moving tags (`testing` or `latest`, and the per-day ones) are moved to the signed
# digest AFTER signing (move-tags.sh), so a run that stops early leaves them on the previous signed image.
set -euo pipefail

channel=${1:?usage: build-tags.sh <testing|latest>}
version=$("$(dirname "$0")/image-version.sh") # <date>-<sha>
date=${version%%-*}
sha=${version#*-}

case "${channel}" in
testing)
	immutable="testing-${sha} testing-${date}-${sha}"
	moving="testing testing-${date}"
	;;
latest)
	immutable="latest-${sha} latest-${date}-${sha} ${date}-${sha}"
	moving="latest latest-${date} ${date}"
	;;
*)
	echo "build-tags.sh: channel must be testing or latest, got '${channel}'" >&2
	exit 2
	;;
esac
echo "immutable=${immutable}"
echo "moving=${moving}"
