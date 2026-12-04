#!/usr/bin/bash
# Our own step: refuse secrets in system_files/, then copy it onto /. The two paths can be overridden for tests.

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

src=${SYSTEM_FILES:-/ctx/system_files}
dest=${SYSTEM_FILES_DEST:-/}

# --- Guard: refuse to build if secrets or private key material ended up in system_files ---
# The image is public: anything in system_files is published. Check names first, then content (this also catches a renamed copy).
forbidden=$(find "${src}" \( -name '*.key' -o -name '*.p12' -o -name '*.pfx' -o -name 'id_rsa*' -o -name 'id_ed25519*' \
	-o -name 'id_ecdsa*' -o -name 'authorized_keys' -o -name '.env' \) -print)
forbidden+=$'\n'$(grep -rIlE -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' "${src}" || true)
forbidden=$(echo "${forbidden}" | sed '/^$/d')
if [[ -n "${forbidden}" ]]; then
	echo "Refusing to build: sensitive files found in system_files:" >&2
	echo "${forbidden}" >&2
	exit 1
fi

# Copy with modes kept (git does not track modes beyond the executable bit: a file that needs one, for example a sudoers.d file, gets its
# chmod in a script here). The placeholder that keeps the empty directory in git is not copied.
tar --exclude='./.gitkeep' -C "${src}" -cf - . | tar -C "${dest}" -xf -

echo "::endgroup::"
