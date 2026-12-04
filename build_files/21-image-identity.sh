#!/usr/bin/bash
# Our own step (Bluefin writes this in 00-image-info.sh): IMAGE_ID, IMAGE_VERSION and PRETTY_NAME in os-release.

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

# The fields os-release(5) defines for this. The version is the build's own channel-neutral one (<YYYYMMDD>-<short sha>, passed in by
# `just build`), the same string as the OCI version label: an image that moves from testing to latest is the same image and keeps
# exactly these fields. The file can be overridden for tests.
file="${OS_RELEASE_FILE:-/usr/lib/os-release}"
set_os_release_field() { # key value: replace the line when it exists, append it otherwise
	local key="$1" value="$2"
	if grep -q "^${key}=" "${file}"; then
		sed -i "s|^${key}=.*|${key}=\"${value}\"|" "${file}"
	else
		[[ -z "$(tail -c1 "${file}")" ]] || echo >>"${file}"
		echo "${key}=\"${value}\"" >>"${file}"
	fi
	grep -qx "${key}=\"${value}\"" "${file}"
}
set_os_release_field IMAGE_ID octarine-server
set_os_release_field IMAGE_VERSION "${IMAGE_VERSION:-unknown}"
# the boot menu entry (ostree titles it from PRETTY_NAME): name and build version, so the entries can be told apart
set_os_release_field PRETTY_NAME "octarineServer (${IMAGE_VERSION:-unknown})"
bash -c '. "$1" && [[ "${IMAGE_ID}" == octarine-server ]]' _ "${file}"
echo "== resulting os-release"
cat "${file}"

echo "::endgroup::"
