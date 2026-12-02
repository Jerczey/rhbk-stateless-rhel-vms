#!/usr/bin/env bash
# Flip primary to require synchronous commit from the Site B standby application_name.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

SLOT="${STANDBY_SLOT:-site_b_standby}"
export PGPASSWORD="${POSTGRES_PASSWORD}"

psql -h "${PRIMARY_HOST}" -p "${PRIMARY_PORT}" -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" <<SQL
ALTER SYSTEM SET synchronous_standby_names = 'FIRST 1 (${SLOT})';
SELECT pg_reload_conf();
SELECT application_name, sync_state, state FROM pg_stat_replication;
SQL

echo "If sync_state shows 'sync' for ${SLOT}, multi-cluster v2 DB requirement is met for the lab."
