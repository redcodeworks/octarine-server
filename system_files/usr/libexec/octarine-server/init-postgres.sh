#!/bin/sh
# Create one login role and its empty database in PostgreSQL (wherever POSTGRES_HOST points). Idempotent: an existing role only gets its
# password set again from the secret, an existing database is left alone. The service migrates its own schema.
# Runs in the postgres image on the lakehouse network. The unit sets POSTGRES_HOST, POSTGRES_PORT, ROLE, DB, ROLE_PASSWORD and PGPASSWORD
# (the admin password); the secrets arrive as environment variables.
set -eu

: "${ROLE:?}" "${DB:?}" "${POSTGRES_HOST:?}" "${POSTGRES_PORT:?}"
: "${ROLE_PASSWORD:?secret of role ${ROLE} is missing (ujust secrets)}" "${PGPASSWORD:?secret postgresql-password is missing (ujust secrets)}"
export PGHOST="$POSTGRES_HOST" PGPORT="$POSTGRES_PORT" PGUSER=postgres PGDATABASE=postgres

# PostgreSQL may be starting, or on another host that is still coming up: wait up to three minutes.
tries=0
until pg_isready -q; do
	tries=$((tries + 1))
	[ "$tries" -le 60 ] || {
		echo "PostgreSQL at $PGHOST:$PGPORT does not answer" >&2
		exit 1
	}
	sleep 3
done

psql -v ON_ERROR_STOP=1 -v pw="$ROLE_PASSWORD" -q <<SQL
SELECT 'CREATE ROLE $ROLE LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$ROLE') \gexec
ALTER ROLE $ROLE LOGIN PASSWORD :'pw';
SELECT 'CREATE DATABASE $DB OWNER $ROLE ENCODING ''UTF8''' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$DB') \gexec
SQL
echo "role $ROLE and database $DB: ready"
