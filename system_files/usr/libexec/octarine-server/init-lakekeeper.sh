#!/bin/sh
# Bootstrap Lakekeeper, register the warehouse and create the namespaces. Idempotent.
# Runs in the Trino image (it has sh and curl) on the lakehouse network, after Lakekeeper is healthy and the schema is migrated.
# Secrets s3-access-key and s3-secret-key arrive as environment variables from the unit.
set -eu

URL=${LAKEKEEPER_URL:?}
S3_ENDPOINT=${S3_ENDPOINT:?}
WAREHOUSE=lakehouse
BUCKET=warehouse
PROJECT_ID=00000000-0000-0000-0000-000000000000
: "${S3_ACCESS_KEY:?secret s3-access-key is missing (ujust secrets)}" "${S3_SECRET_KEY:?secret s3-secret-key is missing (ujust secrets)}"

# Lakekeeper may still be starting (or on another host): wait up to three minutes for its health endpoint.
tries=0
until curl -fsS "$URL/health" >/dev/null 2>&1; do
	tries=$((tries + 1))
	[ "$tries" -le 60 ] || {
		echo "Lakekeeper at $URL does not answer" >&2
		exit 1
	}
	sleep 3
done

# One-time server initialisation.
if curl -fsS "$URL/management/v1/info" | grep -q '"bootstrapped":true'; then
	echo "bootstrap: already done"
else
	curl -fsS -X POST "$URL/management/v1/bootstrap" -H 'Content-Type: application/json' -d '{"accept-terms-of-use":true}' >/dev/null
	echo "bootstrap: done"
fi

# The warehouse: SeaweedFS has path-style addressing, no TLS and no STS.
if curl -fsS "$URL/management/v1/warehouse" | grep -q "\"name\":\"$WAREHOUSE\""; then
	echo "warehouse $WAREHOUSE: exists"
else
	curl -fsS -X POST "$URL/management/v1/warehouse" -H 'Content-Type: application/json' -d "{
  \"warehouse-name\": \"$WAREHOUSE\",
  \"project-id\": \"$PROJECT_ID\",
  \"storage-profile\": {\"type\": \"s3\", \"bucket\": \"$BUCKET\", \"key-prefix\": \"$WAREHOUSE\", \"region\": \"us-east-1\",
    \"endpoint\": \"$S3_ENDPOINT\", \"path-style-access\": true, \"flavor\": \"s3-compat\", \"sts-enabled\": false},
  \"storage-credential\": {\"type\": \"s3\", \"credential-type\": \"access-key\",
    \"aws-access-key-id\": \"$S3_ACCESS_KEY\", \"aws-secret-access-key\": \"$S3_SECRET_KEY\"}
}" >/dev/null
	echo "warehouse $WAREHOUSE: created"
fi

# The medallion namespaces. Lakekeeper addresses a warehouse by its id prefix, which /v1/config reports.
CATALOG="$URL/catalog"
PREFIX=$(curl -fsS "$CATALOG/v1/config?warehouse=$WAREHOUSE" | grep -o '"prefix":"[^"]*"' | cut -d'"' -f4)
[ -n "$PREFIX" ] || {
	echo "could not resolve the warehouse prefix" >&2
	exit 1
}
existing=$(curl -fsS "$CATALOG/v1/$PREFIX/namespaces")
# default: the session default of JDBC clients; bronze, silver, gold: the medallion layers; bi: sandbox for dashboards.
for ns in default bronze silver gold bi; do
	if echo "$existing" | grep -q "\[\"$ns\"\]"; then
		echo "namespace $ns: exists"
		continue
	fi
	code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$CATALOG/v1/$PREFIX/namespaces" -H 'Content-Type: application/json' \
		-d "{\"namespace\":[\"$ns\"],\"properties\":{}}")
	if [ "$code" = 200 ] || [ "$code" = 409 ]; then
		echo "namespace $ns: created"
	else
		echo "namespace $ns: failed (HTTP $code)" >&2
		exit 1
	fi
done
