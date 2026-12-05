#!/bin/sh
# Create the login roles and empty databases of the lakehouse services in PostgreSQL. Idempotent: an existing role only gets its
# password set again from the secret, an existing database is left alone. Each service migrates its own schema.
# Runs in the postgres image on the lakehouse network. Secrets arrive as environment variables from the unit.
set -eu

export PGHOST=pgsql PGUSER=postgres PGDATABASE=postgres
# PGPASSWORD is set by the unit (secret postgresql-password).

ensure() { # role database password
	role=$1 db=$2 pw=$3
	[ -n "$pw" ] || {
		echo "no password for role $role: create its secret first (ujust secrets)" >&2
		exit 1
	}
	psql -v ON_ERROR_STOP=1 -v pw="$pw" -q <<SQL
SELECT 'CREATE ROLE $role LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$role') \gexec
ALTER ROLE $role LOGIN PASSWORD :'pw';
SELECT 'CREATE DATABASE $db OWNER $role ENCODING ''UTF8''' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$db') \gexec
SQL
	echo "role $role and database $db: ready"
}

ensure lakekeeper lakekeeper "${LAKEKEEPER_DB_PASSWORD:-}"
