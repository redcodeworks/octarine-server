#!/usr/bin/bash
# Derived from ublue-os/bluefin build_files/base/00-image-info.sh (Apache-2.0, https://github.com/ublue-os/bluefin) through octarine-os; modified for octarine-server.
# Deviation: Bluefin writes image-info.json and rewrites os-release here. Ours only logs the base image, so the build log says what this
# build started from; the image identity is written by 21-image-identity.sh.

echo "::group:: ===$(basename "$0")==="

set -xeuo pipefail

echo "== base image os-release"
cat /usr/lib/os-release

echo "::endgroup::"
