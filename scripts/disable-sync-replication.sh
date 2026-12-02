#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"
export PGPASSWORD="${POSTGRES_PASSWORD}"

psql -h "${PRIMARY_HOST}" -p "${PRIMARY_PORT}" -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" <<SQL
ALTER SYSTEM SET synchronous_standby_names = '';
SELECT pg_reload_conf();
SHOW synchronous_standby_names;
SQL
echo "Primary no longer waits on a sync standby (async / solo-primary mode)."
