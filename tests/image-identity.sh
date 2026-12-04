#!/usr/bin/env bash
# build_files/21-image-identity.sh writes IMAGE_ID, IMAGE_VERSION and PRETTY_NAME, and keeps the rest of os-release.
source "$(dirname "$0")/lib.sh"
file="${tmp}/os-release"
# the shape of the uCore base: a PRETTY_NAME of its own, no IMAGE_ID, no trailing newline problems
cat >"${file}" <<'EOF2'
NAME="Fedora Linux"
VERSION="45.20261118.3.1 (CoreOS)"
ID=fedora
VARIANT_ID=coreos
PRETTY_NAME="Fedora CoreOS 45.20261118.3.1 (uCore HCI)"
EOF2
run() { OS_RELEASE_FILE="${file}" IMAGE_VERSION=20261204-abc1234 bash "${root}/build_files/21-image-identity.sh"; }
assert_ok "the script runs" run
# shellcheck disable=SC1090
read -r id version pretty variant < <(. "${file}" && echo "${IMAGE_ID} ${IMAGE_VERSION} ${PRETTY_NAME// /_} ${VARIANT_ID}")
assert_eq "IMAGE_ID" "octarine-server" "${id}"
assert_eq "IMAGE_VERSION" "20261204-abc1234" "${version}"
assert_eq "PRETTY_NAME shows the boot menu entry" "octarineServer_(20261204-abc1234)" "${pretty}"
assert_eq "other fields stay" "coreos" "${variant}"
assert_eq "a field is not duplicated on a second run" "1" "$(run >/dev/null 2>&1 && grep -c '^IMAGE_ID=' "${file}")"
finish
