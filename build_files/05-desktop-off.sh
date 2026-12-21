#!/usr/bin/bash
# Our own step: Xfce is installed (packages/packages.txt) but OFF. The image keeps booting headless: the default target is
# multi-user.target and the display manager is not enabled. Fedora's preset 85-display-manager.preset says `enable lightdm.service`,
# so installing the lightdm package can enable it (its RPM scriptlet applies the presets); this step undoes that, explicitly.
# `ujust desktop on` is how an admin turns it on, per node.

echo "::group:: ===$(basename "$0")==="

set -eoux pipefail

systemctl=${SYSTEMCTL:-systemctl} # the override is for tests
etc=${SYSTEMD_ETC:-/etc/systemd/system}

"${systemctl}" disable lightdm.service
"${systemctl}" set-default multi-user.target
# `enable` also made display-manager.service an alias of the display manager; nothing may be left of it
rm -f "${etc}/display-manager.service"

echo "::endgroup::"
