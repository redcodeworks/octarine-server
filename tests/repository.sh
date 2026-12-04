#!/usr/bin/env bash
# Facts the pipeline relies on: the names agree everywhere, the signing key is public and the private key is ignored.
source "$(dirname "$0")/lib.sh"

name=$(sed -n 's/^IMAGE_NAME=//p' "${root}/config/image.env" | tr -d '"')
assert_eq "IMAGE_NAME" "octarine-server" "${name}"
assert_ok "build_files/21-image-identity.sh writes IMAGE_ID ${name}" grep -q "set_os_release_field IMAGE_ID ${name}" "${root}/build_files/21-image-identity.sh"
assert_ok "the smoke test checks IMAGE_ID ${name}" grep -q "IMAGE_ID == ${name}" "${root}/.github/scripts/smoke.sh"
assert_eq "the base image default is uCore HCI" "ghcr.io/ublue-os/ucore-hci" "$(sed -n 's/^BASE_IMAGE=//p' "${root}/config/image.env")"
assert_eq "the base tag default is stable" "stable" "$(sed -n 's/^BASE_TAG=//p' "${root}/config/image.env")"

assert_eq "cosign.pub is a public key" "-----BEGIN PUBLIC KEY-----" "$(head -n1 "${root}/cosign.pub")"
assert_ok "cosign.pub parses as a public key" openssl pkey -pubin -in "${root}/cosign.pub" -noout
assert_ok "the base's public key parses" openssl pkey -pubin -in "${root}/keys/ublue-os-cosign.pub" -noout
# the private key must be ignored by git and by the container build
git -C "${root}" check-ignore -q cosign.key || fail "cosign.key is not git-ignored"
grep -qx 'cosign.key' "${root}/.containerignore" || fail "cosign.key is not in .containerignore"
# no tracked file carries a private key
tracked=$(git -C "${root}" ls-files)
[[ -z "$(grep -x 'cosign.key' <<<"${tracked}" || true)" ]] || fail "cosign.key is tracked"
keyblocks=$(cd "${root}" && git ls-files -z | xargs -0 grep -lE -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' -- 2>/dev/null | grep -v '^tests/' || true)
[[ -z "${keyblocks}" ]] || fail "a tracked file holds a private key block: ${keyblocks}"

# every script that a workflow or a recipe runs exists and is executable
for f in "${root}"/.github/scripts/*.sh "${root}"/build_files/*.sh "${root}"/tests/*.sh "${root}"/githooks/*; do
	[[ -x "${f}" ]] || fail "${f#"${root}"/} is not executable"
done
finish
