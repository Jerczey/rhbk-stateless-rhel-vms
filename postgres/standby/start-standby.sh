#!/usr/bin/env bash
# Start streaming standby — bypass run-postgresql (it ALTER ROLEs and breaks recovery).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NAME=kc-pg-standby

# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

DATA="${HOME}/kc-pg-standby-data"

if podman unshare test -f "${DATA}/userdata/PG_VERSION"; then
  PGDATA_CTR=/var/lib/pgsql/data/userdata
elif podman unshare test -f "${DATA}/PG_VERSION"; then
  PGDATA_CTR=/var/lib/pgsql/data
else
  echo "No standby data. Run ./postgres/standby/configure-standby.sh first." >&2
  exit 1
fi

podman unshare chmod 0700 "${DATA}"
[[ "${PGDATA_CTR}" == */userdata ]] && podman unshare chmod 0700 "${DATA}/userdata"
podman unshare bash -c "sed -i \"s|^include .*/openshift-custom-postgresql.conf|# &|\" ${DATA}/postgresql.conf ${DATA}/userdata/postgresql.conf 2>/dev/null || true"
podman unshare rm -f "${DATA}/userdata/postmaster.pid" "${DATA}/postmaster.pid" 2>/dev/null || true
podman rm -f "${NAME}" >/dev/null 2>&1 || true

podman run -d --name "${NAME}" --memory=512m --security-opt label=disable \
  --entrypoint postgres \
  -p 5432:5432 \
  -v "${DATA}:/var/lib/pgsql/data:U" \
  "${POSTGRES_IMAGE}" \
  -D "${PGDATA_CTR}"

echo "Standby container ${NAME} started (host ${DATA} → ${PGDATA_CTR})."
