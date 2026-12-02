#!/usr/bin/env bash
# Lab Postgres primary via rootless Podman on Site A.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NAME=kc-pg-primary

# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

DATA="${HOME}/kc-pg-primary-data"
mkdir -p "${DATA}"
podman unshare rm -f "${DATA}/userdata/postmaster.pid" "${DATA}/postmaster.pid" 2>/dev/null || true
podman rm -f "${NAME}" >/dev/null 2>&1 || true

podman run -d --name "${NAME}" --memory=768m --security-opt label=disable \
  -e POSTGRESQL_USER="${POSTGRES_USER}" \
  -e POSTGRESQL_PASSWORD="${POSTGRES_PASSWORD}" \
  -e POSTGRESQL_DATABASE="${POSTGRES_DB}" \
  -e POSTGRESQL_ADMIN_PASSWORD="${POSTGRES_PASSWORD}" \
  -e POSTGRESQL_MAX_CONNECTIONS="${POSTGRESQL_MAX_CONNECTIONS:-200}" \
  -p "${PRIMARY_PORT}:5432" \
  -v "${DATA}:/var/lib/pgsql/data:U" \
  -v "${ROOT}/postgres/primary/postgresql.conf:/opt/app-root/src/postgresql-cfg/99-lab-replication.conf:ro" \
  "${POSTGRES_IMAGE}"

echo "Primary Postgres on :${PRIMARY_PORT} (data ${DATA}, image ${POSTGRES_IMAGE})"
