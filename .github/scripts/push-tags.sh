#!/usr/bin/env bash
# Publish one built image under several tags with ONE manifest digest: the first tag is pushed with `podman push --digestfile`, every other
# tag is a registry-side copy of that digest (`skopeo copy --all --preserve-digests`), so all tags point at the same manifest and one
# signature (which belongs to the digest) covers them. After each step the digest of the tag is read back and must be the pushed one.
# Usage: push-tags.sh <local-image> <registry-image> <tag> [<tag>...]     Output: digests=<digest> (also to $GITHUB_OUTPUT when set)
set -euo pipefail

local_image=${1:?usage: push-tags.sh <local-image> <registry-image> <tag>...}
registry_image=${2:?}
first=${3:?}
shift 3
retry="$(dirname "$0")/retry.sh"

digest_of() { skopeo inspect --raw "docker://$1" | sha256sum | sed 's/ .*//; s/^/sha256:/'; }
# reads can lag a write: poll until the tag shows the expected digest
settled() { # tag digest
	for _ in 1 2 3 4 5 6; do
		[[ "$(digest_of "${registry_image}:$1")" == "$2" ]] && return 0
		sleep 5
	done
	echo "::error::${registry_image}:$1 does not show $2" >&2
	return 1
}

digestfile=$(mktemp)
trap 'rm -f "${digestfile}"' EXIT
"${retry}" podman push --digestfile "${digestfile}" "${local_image}" "docker://${registry_image}:${first}"
digest=$(<"${digestfile}")
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || {
	echo "::error::podman wrote no digest" >&2
	exit 1
}
settled "${first}" "${digest}"
for tag in "$@"; do
	"${retry}" skopeo copy --all --preserve-digests "docker://${registry_image}@${digest}" "docker://${registry_image}:${tag}"
	settled "${tag}" "${digest}"
done

echo "pushed ${first} $* -> ${digest}" >&2
echo "digests=${digest}"
[[ -z "${GITHUB_OUTPUT:-}" ]] || echo "digests=${digest}" >>"${GITHUB_OUTPUT}"
