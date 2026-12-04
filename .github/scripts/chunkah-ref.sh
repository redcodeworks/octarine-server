#!/usr/bin/env bash
# Print the pinned chunkah image reference <image>@<digest> (config/chunkah.env) after cosign accepted its keyless signature (the GitHub
# Actions OIDC issuer, an identity under github.com/coreos/chunkah/), and pull it. An image that does not verify is not trusted: exit 1.
set -euo pipefail

here=$(dirname "$0")
file="${here}/../../config/chunkah.env"
get() { sed -n "s/^$1=//p" "${file}" | head -n1; }
image=$(get CHUNKAH_IMAGE)
digest=$(get CHUNKAH_DIGEST)
[[ "${image}" =~ ^[a-z0-9.-]+(:[0-9]+)?(/[a-z0-9._-]+)+$ ]] || {
	echo "bad CHUNKAH_IMAGE '${image}'" >&2
	exit 1
}
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || {
	echo "bad CHUNKAH_DIGEST '${digest}'" >&2
	exit 1
}
ref="${image}@${digest}"

"${here}/retry.sh" cosign verify --certificate-oidc-issuer https://token.actions.githubusercontent.com \
	--certificate-identity-regexp '^https://github.com/coreos/chunkah/' "${ref}" >/dev/null 2>&1 || {
	echo "cosign verification of ${ref} failed: the chunkah image is not trusted, nothing is rechunked (a changed signing identity upstream, or a bad pin: check config/chunkah.env)" >&2
	exit 1
}
"${here}/retry.sh" podman pull -q "${ref}" >/dev/null
echo "${ref}"
