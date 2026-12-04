#!/usr/bin/env bash
# Resolve the FLOATING base image (${BASE_IMAGE}:${BASE_TAG}, uCore's `stable` by default) to a digest ONCE at the start of a run and verify its cosign
# signature with Universal Blue's pinned key; the build then runs FROM that digest, so one run uses one base, and a base that is not signed
# by that key never gets built on (fail closed).
#
# Environment: BASE_IMAGE and BASE_TAG (default: the values in config/image.env), KEY (default keys/ublue-os-cosign.pub),
# GITHUB_ENV, GITHUB_OUTPUT and GITHUB_STEP_SUMMARY when set. Prints BASE_PIN=sha256:<digest of the tag's manifest list> and exports it.
# uCore signs the manifest list itself, so the digest that identifies the tag is the one that is verified.
set -euo pipefail

here=$(dirname "$0")
retry="${here}/retry.sh"
env_file="${here}/../../config/image.env"
from_env_file() { sed -n "s/^$1=//p" "${env_file}" | head -n1 | tr -d '"'; }
image=${BASE_IMAGE:-$(from_env_file BASE_IMAGE)}
tag=${BASE_TAG:-$(from_env_file BASE_TAG)}
key=${KEY:-${here}/../../keys/ublue-os-cosign.pub}
[[ -n "${image}" && -n "${tag}" ]] || {
	echo "::error::BASE_IMAGE or BASE_TAG is empty (repository variable and config/image.env)" >&2
	exit 1
}
base="${image}:${tag}"

manifest=$(mktemp)
trap 'rm -f "${manifest}"' EXIT
"${retry}" skopeo inspect --raw "docker://${base}" >"${manifest}" || {
	echo "::error::cannot read ${base} (does the tag exist? skopeo list-tags docker://${image}); nothing was built" >&2
	exit 1
}
pin="sha256:$(sha256sum <"${manifest}" | sed 's/ .*//')"
[[ "${pin}" =~ ^sha256:[0-9a-f]{64}$ ]] || {
	echo "::error::no digest for ${base}" >&2
	exit 1
}

"${retry}" cosign verify --key "${key}" "${image}@${pin}" >/dev/null || {
	echo "::error::${base} (${pin}) is not signed by ${key}, or the signature could not be read: the build stops. If it keeps failing, Universal Blue may have rotated its key (compare with https://github.com/ublue-os/ucore/blob/main/cosign.pub) or may still be publishing the signature (re-run later)." >&2
	exit 1
}

echo "BASE_PIN=${pin}"
[[ -z "${GITHUB_ENV:-}" ]] || echo "BASE_PIN=${pin}" >>"${GITHUB_ENV}"
[[ -z "${GITHUB_OUTPUT:-}" ]] || echo "pin=${pin}" >>"${GITHUB_OUTPUT}"
[[ -z "${GITHUB_STEP_SUMMARY:-}" ]] || echo "Base image: \`${base}\` resolved ONCE to \`${pin}\` and verified with \`${key}\`; the build is FROM that digest." >>"${GITHUB_STEP_SUMMARY}"
