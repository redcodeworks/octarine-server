#!/usr/bin/env bash
# Move the MOVING tags (`testing` or `latest`, and the per-day ones) of an image to a digest that is already pushed and SIGNED: a registry-side
# copy that keeps the digest, then a read-back. The one step that runs AFTER signing, so a run that stops at any earlier point leaves the
# moving tags on the previous signed image. No tag: nothing to do.
# Usage: move-tags.sh <registry-image> <digest> [<tag>...]
set -euo pipefail

image=${1:?usage: move-tags.sh <registry-image> <digest> [<tag>...]}
digest=${2:?}
shift 2
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || {
	echo "move-tags.sh: '${digest}' is not a digest" >&2
	exit 1
}

for tag in "$@"; do
	"$(dirname "$0")/retry.sh" skopeo copy --all --preserve-digests "docker://${image}@${digest}" "docker://${image}:${tag}"
	for _ in 1 2 3 4 5 6; do
		now=$(skopeo inspect --raw "docker://${image}:${tag}" | sha256sum | sed 's/ .*//; s/^/sha256:/')
		[[ "${now}" == "${digest}" ]] && break
		sleep 5
	done
	[[ "${now}" == "${digest}" ]] || {
		echo "::error::${image}:${tag} shows ${now}, not ${digest}" >&2
		exit 1
	}
	echo "moved ${tag} -> ${digest}"
done
