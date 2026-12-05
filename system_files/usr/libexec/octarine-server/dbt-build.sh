#!/bin/sh
# Wait (bounded) until Trino answers and has loaded its catalogs, then run dbt with the arguments given (the unit passes `build`).
# Runs in the dbt image. `build`, not `run`: the tests run with the models, so a load that parsed but is wrong fails the pipeline.
# DBT_HOST and DBT_PORT (Trino, from stack.env) come from the unit; the project and its profiles.yml are the owner's, in /dbt.
set -eu

: "${DBT_HOST:?}" "${DBT_PORT:?}"
tries=0
until python3 - "http://${DBT_HOST}:${DBT_PORT}/v1/info" <<'PY' 2>/dev/null; do
import json, sys, urllib.request
sys.exit(0 if json.load(urllib.request.urlopen(sys.argv[1], timeout=5)).get("starting") is False else 1)
PY
	tries=$((tries + 1))
	[ "$tries" -le 60 ] || {
		echo "Trino at ${DBT_HOST}:${DBT_PORT} is not ready" >&2
		exit 1
	}
	sleep 3
done

exec dbt "$@"
