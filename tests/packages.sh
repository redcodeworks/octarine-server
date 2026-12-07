#!/usr/bin/env bash
# build_files/04-packages.sh: an empty list installs nothing, comments and blanks are ignored, names go to one dnf call.
source "$(dirname "$0")/lib.sh"

# a fake dnf and rpm that record their arguments
mkdir -p "${tmp}/bin"
printf '#!/usr/bin/env bash\necho "$@" >>"%s/dnf.log"\n' "${tmp}" >"${tmp}/bin/dnf"
printf '#!/usr/bin/env bash\ntrue\n' >"${tmp}/bin/rpm"
chmod +x "${tmp}/bin/dnf" "${tmp}/bin/rpm"
run() { PATH="${tmp}/bin:${PATH}" PACKAGE_LIST="$1" bash "${root}/build_files/04-packages.sh"; }

assert_ok "the repository's own list is accepted" run "${root}/packages/packages.txt"
assert_ok "the repository installs just (ujust) and the Xfce session, in one dnf call" grep -qE "^-y install --setopt=install_weak_deps=False .*\bjust\b.*\bxfce4-session\b" "${tmp}/dnf.log"
assert_eq "one dnf call" "1" "$(wc -l <"${tmp}/dnf.log" | tr -d ' ')"
rm -f "${tmp}/dnf.log"
printf '# nothing\n\n' >"${tmp}/empty.txt"
assert_ok "an empty list is accepted" run "${tmp}/empty.txt"
assert_fails "an empty list does not call dnf" test -e "${tmp}/dnf.log"

printf '# comment\n\nhtop   # trailing comment\n  \nnmap\n' >"${tmp}/list.txt"
assert_ok "a list with comments is accepted" run "${tmp}/list.txt"
assert_eq "one dnf call with both names" "-y install --setopt=install_weak_deps=False htop nmap" "$(cat "${tmp}/dnf.log")"
finish
