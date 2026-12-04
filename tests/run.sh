#!/usr/bin/env bash
# Run every test: the Python unit tests (standard library only) and each tests/*.sh. Every failure is listed, exit 1 at the end.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

fail=0
if python3 -I -m unittest discover -s tests -p 'test_*.py' -v; then echo "PASS python unit tests"; else
	echo "FAIL python unit tests"
	fail=1
fi
for t in tests/*.sh; do
	[[ "${t}" == tests/run.sh || "${t}" == tests/lib.sh ]] && continue
	if out=$(bash "${t}" 2>&1); then echo "PASS ${t}"; else
		echo "FAIL ${t}"
		echo "${out}"
		fail=1
	fi
done
exit "${fail}"
