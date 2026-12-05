#!/usr/bin/env bash
# The init scripts of system_files/usr/libexec/octarine-server run in containers at start; here they run for real where they need no
# server: the Trino configuration is written with the secrets in the right files, and a missing secret stops a script before it acts.
source "$(dirname "$0")/lib.sh"
d="${root}/system_files/usr/libexec/octarine-server"

for s in "${d}"/*.sh; do assert_ok "$(basename "${s}") is executable" test -x "${s}"; done

# Trino configuration
mkdir -p "${tmp}/conf"
run_trino() { env -i PATH="${PATH}" CONF_DIR="${tmp}/conf" S3_ACCESS_KEY=AK123 S3_SECRET_KEY=SK456 PG_PASSWORD=PW789 LAKEKEEPER_URL=http://lk.example:8181 S3_ENDPOINT=http://s3.example:8333 POSTGRES_HOST=db.example POSTGRES_PORT=5433 sh "${d}/init-trino-conf.sh"; }
assert_ok "the Trino configuration is written" run_trino
for f in node.properties jvm.config config.properties exchange-manager.properties catalog/iceberg.properties catalog/postgresql.properties; do
	assert_ok "${f} exists" test -s "${tmp}/conf/${f}"
done
assert_ok "the S3 key lands in the iceberg catalog" grep -q '^s3.aws-access-key=AK123$' "${tmp}/conf/catalog/iceberg.properties"
assert_ok "the S3 secret lands in the exchange manager" grep -q '^exchange.s3.aws-secret-key=SK456$' "${tmp}/conf/exchange-manager.properties"
assert_ok "the database password lands in the postgresql catalog" grep -q '^connection-password=PW789$' "${tmp}/conf/catalog/postgresql.properties"
assert_ok "the endpoints from the config land in the catalogs" grep -q "^iceberg.rest-catalog.uri=http://lk.example:8181/catalog$" "${tmp}/conf/catalog/iceberg.properties"
assert_ok "a remote PostgreSQL is used" grep -q "jdbc:postgresql://db.example:5433/postgres" "${tmp}/conf/catalog/postgresql.properties"
assert_ok "a remote S3 endpoint is used" grep -q "^s3.endpoint=http://s3.example:8333$" "${tmp}/conf/catalog/iceberg.properties"
assert_eq "catalog files are world-readable (the container uid differs)" "644" "$(stat -c %a "${tmp}/conf/catalog/iceberg.properties")"
assert_ok "rerunning changes nothing" run_trino

# a missing secret stops the scripts before they do anything
assert_fails "Trino config without a secret fails" env -i PATH="${PATH}" CONF_DIR="${tmp}/none" LAKEKEEPER_URL=x S3_ENDPOINT=x POSTGRES_HOST=x POSTGRES_PORT=1 sh "${d}/init-trino-conf.sh"
assert_fails "no config is written without a secret" test -e "${tmp}/none"
assert_fails "init-lakekeeper without S3 keys fails" env -i PATH="${PATH}" LAKEKEEPER_URL=x S3_ENDPOINT=x sh "${d}/init-lakekeeper.sh"
assert_fails "init-postgres without a role password fails" env -i PATH="${PATH}" ROLE=r DB=d POSTGRES_HOST=x POSTGRES_PORT=1 PGPASSWORD=p sh "${d}/init-postgres.sh"
assert_fails "init-airflow without its secrets fails" env -i PATH="${PATH}" POSTGRES_HOST=x POSTGRES_PORT=1 bash "${d}/init-airflow.sh"
assert_fails "init-superset without its secrets fails" env -i PATH="${PATH}" TRINO_HOST=x TRINO_PORT=1 bash "${d}/init-superset.sh"
finish
