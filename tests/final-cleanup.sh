#!/usr/bin/env bash
# build_files/final-cleanup.sh empties /boot, /run, /tmp and /var (except /var/cache) and leaves /var/tmp usable.
source "$(dirname "$0")/lib.sh"
r="${tmp}/root"
mkdir -p "${r}/boot/grub" "${r}/run/x" "${r}/tmp" "${r}/var/cache/libdnf5" "${r}/var/lib/dnf" "${r}/var/log"
touch "${r}/boot/vmlinuz" "${r}/run/pid" "${r}/tmp/file" "${r}/var/log/dnf5.log" "${r}/var/cache/libdnf5/keep"
assert_ok "the script runs" env CLEANUP_ROOT="${r}" bash "${root}/build_files/final-cleanup.sh"
assert_eq "/boot is empty" "" "$(ls -A "${r}/boot")"
assert_fails "files in /run are gone" test -e "${r}/run/pid"
assert_fails "files in /tmp are gone" test -e "${r}/tmp/file"
assert_fails "/var/lib is gone" test -e "${r}/var/lib"
assert_fails "/var/log is gone" test -e "${r}/var/log"
assert_ok "the build cache survives" test -f "${r}/var/cache/libdnf5/keep"
assert_eq "/var/tmp is sticky and world-writable" "1777" "$(stat -c %a "${r}/var/tmp")"
finish
