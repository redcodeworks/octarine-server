#!/usr/bin/bash
# The last step of the image build: leave nothing behind that `bootc container lint` warns about. Modeled on uCore's own cleanup.sh
# (ublue-os/ucore, ucore/cleanup.sh), which does the same after each of its stages.
#   /boot         must be empty
#   /run, /tmp    are runtime-only: whatever package scriptlets left there is removed
#   /var          must not carry image content (/var/cache is the build's cache mount and is left alone); a package that ships files
#                 under /var needs a tmpfiles.d entry that recreates them at boot, which this script does not generate (octarine-os's
#                 final-cleanup.sh does; port it when the first such package arrives)
echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

root=${CLEANUP_ROOT:-} # the override is for tests: a directory laid out like /

find "${root}/boot" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
for d in run tmp; do find "${root}/${d}" -mindepth 1 -maxdepth 1 ! -type d -exec rm -rf {} + 2>/dev/null || true; done
find "${root}/var" -mindepth 1 -maxdepth 1 ! -name cache -exec rm -rf {} +
mkdir -p "${root}/var/tmp"
chmod 1777 "${root}/var/tmp"

echo "::endgroup::"
