#!/usr/bin/env bash
# build_files/05-desktop-off.sh: the display manager is disabled, the default target is multi-user, and the alias link is removed.
source "$(dirname "$0")/lib.sh"
mkdir -p "${tmp}/bin" "${tmp}/etc"
printf '#!/usr/bin/env bash\necho "$@" >>"%s/systemctl.log"\n' "${tmp}" >"${tmp}/bin/systemctl"
chmod +x "${tmp}/bin/systemctl"
ln -s /usr/lib/systemd/system/lightdm.service "${tmp}/etc/display-manager.service"
run() { SYSTEMCTL="${tmp}/bin/systemctl" SYSTEMD_ETC="${tmp}/etc" bash "${root}/build_files/05-desktop-off.sh"; }
assert_ok "the step runs" run
assert_eq "it disables lightdm and sets the headless target" "disable lightdm.service|set-default multi-user.target" "$(paste -sd'|' "${tmp}/systemctl.log")"
assert_fails "the display-manager alias is removed" test -L "${tmp}/etc/display-manager.service"
assert_ok "a second run works" run
finish
