#!/usr/bin/env bash
# build_files/01-signature-policy.sh adds the rule for this image's registry path and keeps the base's rules.
source "$(dirname "$0")/lib.sh"

mkdir -p "${tmp}/ctx" "${tmp}/etc/containers" "${tmp}/pki"
cp "${root}/cosign.pub" "${tmp}/ctx/cosign.pub"
# the shape of uCore's policy: its own sigstore rule for ublue-os and a catch-all
cat >"${tmp}/etc/containers/policy.json" <<'JSON'
{
    "default": [{"type": "insecureAcceptAnything"}],
    "transports": {
        "docker": {
            "ghcr.io/ublue-os": [{"type": "sigstoreSigned", "keyPath": "/etc/pki/containers/ublue-os.pub", "signedIdentity": {"type": "matchRepository"}}],
            "": [{"type": "insecureAcceptAnything"}]
        }
    }
}
JSON
run() { CTX="${tmp}/ctx" POLICY_FILE="${tmp}/etc/containers/policy.json" CONTAINERS_ETC="${tmp}/etc/containers" PKI_DIR="${tmp}/pki" \
	IMAGE_ORG=RedCodeWorks IMAGE_NAME=Octarine-Server bash "${root}/build_files/01-signature-policy.sh"; }
assert_ok "the script runs" run

policy="${tmp}/etc/containers/policy.json"
assert_eq "our scope is a sigstore rule (names are lower-cased)" "sigstoreSigned" "$(jq -r '.transports.docker["ghcr.io/redcodeworks/octarine-server"][0].type' "${policy}")"
assert_eq "our rule points at the key path of the image" "/etc/pki/containers/redcodeworks-octarine-server.pub" "$(jq -r '.transports.docker["ghcr.io/redcodeworks/octarine-server"][0].keyPath' "${policy}")"
assert_eq "the matchRepository identity is required" "matchRepository" "$(jq -r '.transports.docker["ghcr.io/redcodeworks/octarine-server"][0].signedIdentity.type' "${policy}")"
for svc in airflow connect superset dbt; do
	assert_eq "the service image ${svc} is verified with the same key" "/etc/pki/containers/redcodeworks-octarine-server.pub" "$(jq -r --arg r "ghcr.io/redcodeworks/octarine-server-${svc}" '.transports.docker[$r][0].keyPath' "${policy}")"
done
assert_eq "the base's ublue-os rule is kept" "sigstoreSigned" "$(jq -r '.transports.docker["ghcr.io/ublue-os"][0].type' "${policy}")"
assert_eq "the catch-all is kept" "insecureAcceptAnything" "$(jq -r '.transports.docker[""][0].type' "${policy}")"
assert_ok "the public key is installed" cmp "${root}/cosign.pub" "${tmp}/pki/redcodeworks-octarine-server.pub"
assert_ok "sigstore attachments are on for the owner" grep -q 'use-sigstore-attachments: true' "${tmp}/etc/containers/registries.d/redcodeworks-octarine-server.yaml"

# a second run (a rebuild on the same layer) changes nothing
before=$(sha256sum <"${policy}")
assert_ok "the script runs again" run
assert_eq "it is idempotent" "${before}" "$(sha256sum <"${policy}")"

# without the inputs it leaves the policy alone instead of failing the build
before=$(sha256sum <"${policy}")
CTX="${tmp}/ctx" POLICY_FILE="${policy}" CONTAINERS_ETC="${tmp}/etc/containers" PKI_DIR="${tmp}/pki" bash "${root}/build_files/01-signature-policy.sh" >/dev/null 2>&1
assert_eq "no IMAGE_ORG: policy untouched" "${before}" "$(sha256sum <"${policy}")"
finish
