#!/usr/bin/env bash
# The version and the tags of a build (.github/scripts/image-version.sh and build-tags.sh).
source "$(dirname "$0")/lib.sh"
export VERSION_DATE=20261204 VERSION_SHA=abc1234

assert_eq "version is <date>-<sha>" "20261204-abc1234" "$("${root}/.github/scripts/image-version.sh")"

out=$("${root}/.github/scripts/build-tags.sh" testing)
assert_eq "testing immutable tags" "immutable=testing-abc1234 testing-20261204-abc1234" "$(sed -n 1p <<<"${out}")"
assert_eq "testing moving tags" "moving=testing testing-20261204" "$(sed -n 2p <<<"${out}")"

out=$("${root}/.github/scripts/build-tags.sh" latest)
assert_eq "latest immutable tags" "immutable=latest-abc1234 latest-20261204-abc1234 20261204-abc1234" "$(sed -n 1p <<<"${out}")"
assert_eq "latest moving tags" "moving=latest latest-20261204 20261204" "$(sed -n 2p <<<"${out}")"

assert_fails "another channel is refused" "${root}/.github/scripts/build-tags.sh" stable
assert_fails "no channel is refused" "${root}/.github/scripts/build-tags.sh"
# the moving tags are never in the list that is pushed before signing
for ch in testing latest; do
	out=$("${root}/.github/scripts/build-tags.sh" "${ch}")
	read -ra moving <<<"$(sed -n 's/^moving=//p' <<<"${out}")"
	for t in "${moving[@]}"; do
		[[ " $(sed -n 's/^immutable=//p' <<<"${out}") " != *" ${t} "* ]] || fail "${ch}: moving tag ${t} is also immutable"
	done
done
finish
