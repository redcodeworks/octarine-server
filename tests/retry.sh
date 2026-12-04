#!/usr/bin/env bash
# .github/scripts/retry.sh: succeeds when a later try passes, fails with the last status when every try fails.
source "$(dirname "$0")/lib.sh"
export RETRY_DELAY=0

# a command that fails twice, then passes
cat >"${tmp}/flaky" <<'SCRIPT'
#!/usr/bin/env bash
n=$(($(cat "$COUNT" 2>/dev/null || echo 0) + 1))
echo "$n" >"$COUNT"
((n >= 3))
SCRIPT
chmod +x "${tmp}/flaky"

export COUNT="${tmp}/count"
RETRY_TRIES=3 "${root}/.github/scripts/retry.sh" "${tmp}/flaky" >/dev/null 2>&1 || fail "a command that passes on the third try should pass with three tries"
assert_eq "three runs were needed" "3" "$(cat "${COUNT}")"

rm -f "${COUNT}"
RETRY_TRIES=2 "${root}/.github/scripts/retry.sh" "${tmp}/flaky" >/dev/null 2>&1
assert_eq "two tries are not enough: the status of the command is kept" "1" "$?"
assert_eq "it stopped after two runs" "2" "$(cat "${COUNT}")"
assert_fails "no command is a usage error" "${root}/.github/scripts/retry.sh"
finish
