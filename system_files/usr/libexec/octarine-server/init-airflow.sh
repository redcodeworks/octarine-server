#!/bin/bash
# Migrate Airflow's metadata schema and create the admin user. Idempotent. Runs in the airflow image (unit init-airflow), after the
# PostgreSQL role exists. Airflow's api-server does not migrate on start: against an empty database it fails and is restarted in a loop.
# The unit sets POSTGRES_HOST, POSTGRES_PORT and the secrets AIRFLOW_DB_PASSWORD, AIRFLOW_ADMIN_PASSWORD, the Fernet, secret and JWT keys.
set -euo pipefail

: "${POSTGRES_HOST:?}" "${POSTGRES_PORT:?}"
: "${AIRFLOW_DB_PASSWORD:?secret airflow-db-password is missing (ujust secrets)}" "${AIRFLOW_ADMIN_PASSWORD:?secret airflow-admin-password is missing (ujust secrets)}"
export AIRFLOW__DATABASE__SQL_ALCHEMY_CONN="postgresql+psycopg2://airflow:${AIRFLOW_DB_PASSWORD}@${POSTGRES_HOST}:${POSTGRES_PORT}/airflow"

airflow db migrate >/dev/null
echo "airflow schema: migrated"

users=$(airflow users list 2>/dev/null || true)
if grep -qw admin <<<"${users}"; then
	echo "airflow admin: exists"
else
	airflow users create --username admin --firstname Admin --lastname User --role Admin \
		--email "${ADMIN_EMAIL:-admin@example.com}" --password "${AIRFLOW_ADMIN_PASSWORD}" >/dev/null
	echo "airflow admin: created"
fi
