#!/usr/bin/env bash
# On Site A primary: create replicator + slot (pg_hba already allows host replication all).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"
# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
SLOT="${STANDBY_SLOT:-site_b_standby}"

ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_A_HOST}" \
  REPLICATION_PASSWORD="${REPLICATION_PASSWORD}" \
  POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
  SLOT="${SLOT}" \
  bash -s <<'REMOTE'
set -euo pipefail
podman exec -e PGPASSWORD="${POSTGRES_PASSWORD}" kc-pg-primary \
  psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -c "DO \$\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'replicator') THEN CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD '${REPLICATION_PASSWORD}'; END IF; END \$\$;" \
  -c "SELECT pg_create_physical_replication_slot('${SLOT}') WHERE NOT EXISTS (SELECT 1 FROM pg_replication_slots WHERE slot_name = '${SLOT}');" \
  -c "SELECT rolname, rolreplication FROM pg_roles WHERE rolname='replicator';" \
  -c "SELECT slot_name FROM pg_replication_slots;"
echo "Replication role/slot ready on primary."
REMOTE
