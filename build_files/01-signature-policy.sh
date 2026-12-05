#!/usr/bin/bash
# Our own step (Bluefin has no file for it): the container signature policy for this image, so that a machine that runs it can
# `bootc switch` and `bootc upgrade` with signature verification (`ostree-image-signed:`).

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# Needs IMAGE_ORG and IMAGE_NAME (Containerfile build args) and cosign.pub. Everything is derived from them, so a fork only changes
# config/image.env and cosign.pub. The three paths can be overridden for tests.
ctx=${CTX:-/ctx}
policy=${POLICY_FILE:-/etc/containers/policy.json}
etc=${CONTAINERS_ETC:-/etc/containers}
pki=${PKI_DIR:-/etc/pki/containers}

if [[ -n "${IMAGE_ORG:-}" && -n "${IMAGE_NAME:-}" && -f "${ctx}/cosign.pub" ]]; then
	org="${IMAGE_ORG,,}"
	name="${IMAGE_NAME,,}"
	key="${pki}/${org}-${name}.pub"
	install -Dm644 "${ctx}/cosign.pub" "${key}"
	# the signature is stored next to the image in the registry (cosign's attachments), which the registry config must allow
	install -Dm644 /dev/stdin "${etc}/registries.d/${org}-${name}.yaml" <<YAML
docker:
  ghcr.io/${org}:
    use-sigstore-attachments: true
YAML
	# uCore's policy (ublue-os-signing) stays as it is; this adds the rule for our own path. The key path is the one the
	# image will have, not the test directory
	# The service images that this repository builds (images/<suffix>, published as <name>-<suffix>) are signed with the same key.
	repos=("${name}")
	# shellcheck disable=SC2086 # the suffixes are a space separated list
	for suffix in ${SERVICE_IMAGE_SUFFIXES:-airflow connect superset dbt}; do repos+=("${name}-${suffix}"); done
	for repo in "${repos[@]}"; do
		tmp=$(mktemp)
		jq --arg ref "ghcr.io/${org}/${repo}" --arg key "/etc/pki/containers/${org}-${name}.pub" \
			'.transports.docker[$ref] = [{"type": "sigstoreSigned", "keyPath": $key, "signedIdentity": {"type": "matchRepository"}}]' \
			"${policy}" >"${tmp}"
		install -m644 "${tmp}" "${policy}"
		rm -f "${tmp}"
	done
else
	echo "IMAGE_ORG, IMAGE_NAME or cosign.pub missing: not adding a signature policy for this image"
fi

echo "::endgroup::"
