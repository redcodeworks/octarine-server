#!/usr/bin/env bash
# build_files/02-system-files.sh copies system_files onto / and refuses secrets.
source "$(dirname "$0")/lib.sh"
run() { SYSTEM_FILES="$1" SYSTEM_FILES_DEST="$2" bash "${root}/build_files/02-system-files.sh"; }

# a clean tree is copied with its modes; the placeholder is not copied
mkdir -p "${tmp}/ok/etc/sudoers.d" "${tmp}/ok/usr/bin" "${tmp}/dest"
touch "${tmp}/ok/.gitkeep"
echo "x" >"${tmp}/ok/etc/sudoers.d/10-test"
chmod 0440 "${tmp}/ok/etc/sudoers.d/10-test"
printf '#!/bin/sh\n' >"${tmp}/ok/usr/bin/tool"
chmod 0755 "${tmp}/ok/usr/bin/tool"
assert_ok "a clean tree is accepted" run "${tmp}/ok" "${tmp}/dest"
assert_ok "files arrive" test -f "${tmp}/dest/etc/sudoers.d/10-test"
assert_eq "modes are kept" "440" "$(stat -c %a "${tmp}/dest/etc/sudoers.d/10-test")"
assert_ok "executables stay executable" test -x "${tmp}/dest/usr/bin/tool"
assert_fails "the placeholder is not copied" test -e "${tmp}/dest/.gitkeep"

# the real system_files of the repository is accepted
mkdir -p "${tmp}/dest2"
assert_ok "the repository's system_files is accepted" run "${root}/system_files" "${tmp}/dest2"

# secrets are refused, by name and by content (a renamed copy)
for name in id_ed25519 cosign.key authorized_keys .env secret.pfx; do
	rm -rf "${tmp}/bad" "${tmp}/dest3"
	mkdir -p "${tmp}/bad/etc" "${tmp}/dest3"
	echo "x" >"${tmp}/bad/etc/${name}"
	assert_fails "${name} is refused" run "${tmp}/bad" "${tmp}/dest3"
	assert_fails "nothing was copied after refusing ${name}" test -e "${tmp}/dest3/etc"
done
rm -rf "${tmp}/bad" "${tmp}/dest3"
mkdir -p "${tmp}/bad/etc" "${tmp}/dest3"
printf -- '-----BEGIN %s PRIVATE KEY-----\nabc\n' "OPENSSH" >"${tmp}/bad/etc/innocent.conf"
assert_fails "a private key under another name is refused" run "${tmp}/bad" "${tmp}/dest3"
finish
