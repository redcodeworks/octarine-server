#!/usr/bin/env bash
# Helpers for the tests: `assert_eq <description> <expected> <actual>`, `assert_ok <description> <command...>`, `assert_fails <description> <command...>`.
# A test sources this file, works in a temporary directory (`tmp`) and calls `finish` last.
set -uo pipefail
# shellcheck disable=SC2034 # used by the tests that source this file
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck disable=SC2034
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failed=0
fail() {
	echo "  not ok: $1" >&2
	failed=1
}
assert_eq() { [[ "$2" == "$3" ]] || fail "$1 (expected '$2', got '$3')"; }
assert_ok() {
	local what=$1
	shift
	"$@" >/dev/null 2>&1 || fail "${what}"
}
assert_fails() {
	local what=$1
	shift
	if "$@" >/dev/null 2>&1; then fail "${what}"; fi
}
finish() { exit "${failed}"; }
