#!/usr/bin/env bash
# Rsync this lab tree (and Keycloak dist if present) to both VMs under /opt/rhbk-lab.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
REMOTE_DIR="${REMOTE_DIR:-/opt/rhbk-lab}"

sync_one() {
  local host="$1"
  local label="$2"
  echo "== sync → ${label} (${SSH_USER}@${host}:${REMOTE_DIR}) =="
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "sudo mkdir -p ${REMOTE_DIR} /opt/keycloak && sudo chown -R ${SSH_USER}:${SSH_USER} ${REMOTE_DIR} /opt/keycloak"
  rsync -az --delete \
    --exclude '.git/' \
    --exclude 'artifacts/' \
    --exclude 'build/' \
    --exclude 'postgres/*/data/' \
    --exclude 'benchmark-results/' \
    -e "ssh ${SSH_OPTS[*]}" \
    "${ROOT}/" "${SSH_USER}@${host}:${REMOTE_DIR}/"

  local kc_src=""
  if [[ -x "${ROOT}/downloads/keycloak-${KC_VERSION}/bin/kc.sh" ]]; then
    kc_src="${ROOT}/downloads/keycloak-${KC_VERSION}/"
  elif [[ -x "${KC_HOME}/bin/kc.sh" ]]; then
    kc_src="${KC_HOME}/"
  fi
  if [[ -n "${kc_src}" ]]; then
    echo "  Keycloak → /opt/keycloak"
    rsync -az --delete -e "ssh ${SSH_OPTS[*]}" "${kc_src}" "${SSH_USER}@${host}:/opt/keycloak/"
  else
    echo "  WARN: Keycloak dist not found locally; run ./scripts/download-keycloak.sh first" >&2
  fi
}

sync_one "${SITE_A_HOST}" site-a
sync_one "${SITE_B_HOST}" site-b
echo "Sync complete."
