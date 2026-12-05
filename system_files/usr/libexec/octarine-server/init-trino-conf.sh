#!/bin/sh
# Write Trino's configuration into the trino-conf volume (mounted at /conf). Trino cannot read a secret from the environment, so the
# S3 and database passwords are literal in the catalog files: the files live in a root-owned Podman volume, not in the image or the
# repository. Rerun (systemctl restart init-trino-conf, then restart trino) after changing a secret.
set -eu

: "${S3_ACCESS_KEY:?secret s3-access-key is missing (ujust secrets)}" "${S3_SECRET_KEY:?secret s3-secret-key is missing (ujust secrets)}"
: "${PG_PASSWORD:?secret postgresql-password is missing (ujust secrets)}"

LAKEKEEPER_URL=${LAKEKEEPER_URL:?}
S3_ENDPOINT=${S3_ENDPOINT:?}
POSTGRES_HOST=${POSTGRES_HOST:?}
POSTGRES_PORT=${POSTGRES_PORT:?}
out=${CONF_DIR:-/conf}
mkdir -p "$out/catalog"

cat >"$out/node.properties" <<EOF
node.environment=lakehouse
node.data-dir=/data/trino
EOF

cat >"$out/jvm.config" <<EOF
-server
-Xmx4G
-XX:InitialRAMPercentage=80
-XX:MaxRAMPercentage=80
-XX:G1HeapRegionSize=32M
-XX:+ExplicitGCInvokesConcurrent
-XX:+ExitOnOutOfMemoryError
-XX:+HeapDumpOnOutOfMemoryError
-XX:ReservedCodeCacheSize=512M
-XX:PerMethodRecompilationCutoff=10000
-XX:PerBytecodeRecompilationCutoff=10000
-Djdk.attach.allowAttachSelf=true
-Dfile.encoding=UTF-8
--sun-misc-unsafe-memory-access=allow
--enable-native-access=ALL-UNNAMED
EOF

# Single node: coordinator and worker in one process. retry-policy=TASK retries a failed task from spooled exchange data instead of
# failing the whole query (needs exchange-manager.properties); interactive clients can switch it off per session.
cat >"$out/config.properties" <<EOF
coordinator=true
node-scheduler.include-coordinator=true
http-server.http.port=8080
discovery.uri=http://localhost:8080
query.max-memory=4GB
query.max-memory-per-node=2GB
retry-policy=TASK
EOF

cat >"$out/exchange-manager.properties" <<EOF
exchange-manager.name=filesystem
exchange.base-directories=s3://exchange
exchange.s3.region=us-east-1
exchange.s3.aws-access-key=$S3_ACCESS_KEY
exchange.s3.aws-secret-key=$S3_SECRET_KEY
exchange.s3.endpoint=$S3_ENDPOINT
exchange.s3.path-style-access=true
EOF

# The Iceberg catalog: Lakekeeper's REST catalog, files on SeaweedFS. Trino cannot use remote signing, so it holds the key itself.
cat >"$out/catalog/iceberg.properties" <<EOF
connector.name=iceberg
iceberg.catalog.type=rest
iceberg.rest-catalog.uri=$LAKEKEEPER_URL/catalog
iceberg.rest-catalog.warehouse=lakehouse
iceberg.format-version=2
fs.native-s3.enabled=true
s3.endpoint=$S3_ENDPOINT
s3.region=us-east-1
s3.path-style-access=true
s3.aws-access-key=$S3_ACCESS_KEY
s3.aws-secret-key=$S3_SECRET_KEY
EOF

# The operational PostgreSQL, queryable beside Iceberg. It uses the postgres superuser; point it at a narrower role if you add one.
cat >"$out/catalog/postgresql.properties" <<EOF
connector.name=postgresql
connection-url=jdbc:postgresql://$POSTGRES_HOST:$POSTGRES_PORT/postgres
connection-user=postgres
connection-password=$PG_PASSWORD
EOF

# The container runs as its own uid and reads these through the volume.
chmod 644 "$out"/*.properties "$out/catalog"/*.properties
echo "trino configuration written to the trino-conf volume"
