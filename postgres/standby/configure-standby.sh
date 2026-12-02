#!/usr/bin/env bash
# Prepare a streaming standby data directory (pg_basebackup) on Site B.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

DATA="${HOME}/kc-pg-standby-data"
SLOT="${STANDBY_SLOT:-site_b_standby}"

if [[ -d "${DATA}" && -n "$(ls -A "${DATA}" 2>/dev/null || true)" ]]; then
  echo "Standby data dir already populated: ${DATA}" >&2
  echo "Remove it deliberately if you want a fresh basebackup." >&2
  exit 1
fi

mkdir -p "${DATA}"

echo "Running pg_basebackup via ${POSTGRES_IMAGE} → ${DATA}"
# Override entrypoint so we invoke pg_basebackup directly (no run-postgresql).
podman run --rm \
  --security-opt label=disable \
  --entrypoint pg_basebackup \
  -e PGPASSWORD="${REPLICATION_PASSWORD}" \
  -v "${DATA}:/backup:U" \
  "${POSTGRES_IMAGE}" \
  -h "${PRIMARY_HOST}" \
  -p "${PRIMARY_PORT}" \
  -U "${REPLICATION_USER}" \
  -D /backup \
  -Fp -Xs -P -R \
  -S "${SLOT}"

# sclorg layout may nest under userdata/ when later mounted at /var/lib/pgsql/data
PGDATA_HOST="${DATA}"
if [[ -f "${DATA}/userdata/PG_VERSION" ]]; then
  PGDATA_HOST="${DATA}/userdata"
elif [[ -f "${DATA}/PG_VERSION" ]]; then
  PGDATA_HOST="${DATA}"
else
  # basebackup wrote flat into /backup — move into userdata for sclorg volume layout
  mkdir -p "${DATA}/userdata"
  # files owned by container uid — use podman unshare
  podman unshare bash -c "shopt -s dotglob; mv ${DATA}/* ${DATA}/userdata/ 2>/dev/null || true; mkdir -p ${DATA}/userdata"
  PGDATA_HOST="${DATA}/userdata"
fi

# Ensure application_name matches sync slot name
podman unshare bash -c "cat > '${PGDATA_HOST}/postgresql.auto.conf' <<EOF
primary_conninfo = 'host=${PRIMARY_HOST} port=${PRIMARY_PORT} user=${REPLICATION_USER} password=${REPLICATION_PASSWORD} application_name=${SLOT}'
primary_slot_name = '${SLOT}'
EOF
touch '${PGDATA_HOST}/standby.signal'
"

echo "Standby data ready at ${DATA} (PGDATA host path ${PGDATA_HOST})."
echo "Start with ./postgres/standby/start-standby.sh"
