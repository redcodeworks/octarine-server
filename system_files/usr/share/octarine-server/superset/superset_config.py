# Superset configuration of the octarine-server stack (mounted into the container by superset.container and init-superset.container).
# Derived from the author's lakehouse stack. Everything comes from the environment and the Podman secrets; nothing is stored here.
import os


def secret(name):
    with open(f"/run/secrets/{name}") as f:
        return f.read().strip()


SECRET_KEY = secret("superset-secret-key")

# Superset's own metadata (dashboards, users, saved charts): a role and database named `superset` in PostgreSQL, created by
# init-postgres-superset. The host is wherever POSTGRES_HOST points.
SQLALCHEMY_DATABASE_URI = (
    f"postgresql+psycopg2://superset:{os.environ['SUPERSET_DB_PASSWORD']}"
    f"@{os.environ['POSTGRES_HOST']}:{os.environ['POSTGRES_PORT']}/superset"
)

# Valkey (Redis protocol) for rate limiting and for chart and data caching, instead of the in-memory defaults.
VALKEY_URI = f"redis://:{secret('valkey-password')}@{os.environ['VALKEY_HOST']}:{os.environ['VALKEY_PORT']}/0"
RATELIMIT_STORAGE_URI = VALKEY_URI
CACHE_CONFIG = {
    "CACHE_TYPE": "RedisCache",
    "CACHE_REDIS_URL": VALKEY_URI,
    "CACHE_KEY_PREFIX": "superset_cache_",
    "CACHE_DEFAULT_TIMEOUT": 300,
}
DATA_CACHE_CONFIG = CACHE_CONFIG
