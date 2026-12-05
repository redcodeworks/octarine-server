#!/bin/bash
# Prepare Superset: schema, admin user, roles and the Trino connections. Idempotent. Runs in the superset image (unit init-superset), after
# the PostgreSQL role exists. The unit sets the endpoints (POSTGRES_*, VALKEY_*, TRINO_*) and the secrets (SUPERSET_DB_PASSWORD,
# ADMIN_PASSWORD, and the files superset-secret-key and valkey-password under /run/secrets, read by superset_config.py).
set -euo pipefail

: "${TRINO_HOST:?}" "${TRINO_PORT:?}"
: "${SUPERSET_DB_PASSWORD:?secret superset-db-password is missing (ujust secrets)}" "${ADMIN_PASSWORD:?secret superset-admin-password is missing (ujust secrets)}"

superset db upgrade >/dev/null
echo "superset schema: migrated"

users=$(superset fab list-users 2>/dev/null || true)
if grep -q "username:admin" <<<"${users}"; then
	echo "superset admin: exists"
else
	superset fab create-admin --username admin --firstname Admin --lastname User \
		--email "${ADMIN_EMAIL:-admin@example.com}" --password "${ADMIN_PASSWORD}" >/dev/null 2>&1
	echo "superset admin: created"
fi

superset init >/dev/null 2>&1
echo "superset roles and permissions: initialised"

# One Superset database connection per Trino catalog. retry_policy=NONE: the cluster may default to TASK for long dbt transforms, which
# spools every exchange through object storage; dashboards want the latency back.
BASE="trino://superset@${TRINO_HOST}:${TRINO_PORT}" python - <<'PYEOF'
import json, os
from superset.app import create_app

CONNECTIONS = [("Iceberg Lakehouse", "iceberg"), ("PostgreSQL", "postgresql")]
EXTRA = json.dumps({"engine_params": {"connect_args": {"session_properties": {"retry_policy": "NONE"}}}})

with create_app().app_context():
    from superset import db
    from superset.models.core import Database
    for name, catalog in CONNECTIONS:
        d = db.session.query(Database).filter_by(database_name=name).first()
        action = "updated" if d else "registered"
        if not d:
            d = Database(database_name=name)
            db.session.add(d)
        d.sqlalchemy_uri, d.extra = f"{os.environ['BASE']}/{catalog}", EXTRA
        d.allow_ctas = d.allow_cvas = d.allow_dml = d.expose_in_sqllab = True
        # Pass the logged-in user through as Trino's session user, so Trino's own access rules can be written per user.
        d.impersonate_user = True
        print(f"database '{name}': {action}")
    db.session.commit()
PYEOF
