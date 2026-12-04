#!/usr/bin/bash
# Derived from ublue-os/bluefin build_files/base/04-packages.sh (Apache-2.0, https://github.com/ublue-os/bluefin) through octarine-os; modified for octarine-server.
# Deviation: Bluefin lists its packages in the script; ours are in packages/packages.txt (one name per line, `#` comments), installed in one
# dnf transaction. An empty list installs nothing.

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

list=${PACKAGE_LIST:-/ctx/packages/packages.txt}
dnf=${DNF:-dnf} # the override is for tests

mapfile -t packages < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "${list}")
if ((${#packages[@]} == 0)); then
	echo "packages.txt is empty: nothing to install"
else
	"${dnf}" -y install --setopt=install_weak_deps=False "${packages[@]}"
	rpm -q "${packages[@]}"
fi

echo "::endgroup::"
