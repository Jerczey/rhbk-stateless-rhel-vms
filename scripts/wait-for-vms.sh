#!/usr/bin/env bash
# Wait until SSH is up on Site A/B (default NAT IPs).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SITE_A_HOST="${SITE_A_HOST:-192.168.122.10}"
SITE_B_HOST="${SITE_B_HOST:-192.168.122.11}"
SSH_USER="${SSH_USER:-admin}"
TIMEOUT_SEC="${TIMEOUT_SEC:-600}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o LogLevel=ERROR)

if [[ -f "${ROOT}/config/lab.env" ]]; then
  # shellcheck disable=SC1091
  source "${ROOT}/config/lab.env"
fi

wait_one() {
  local host="$1"
  local label="$2"
  local start
  start=$(date +%s)
  echo -n "Waiting for SSH ${label} (${SSH_USER}@${host}) "
  while true; do
    if ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" 'cloud-init status --wait 2>/dev/null || true; echo OK' 2>/dev/null | grep -q OK; then
      echo " ready"
      return 0
    fi
    if (( $(date +%s) - start > TIMEOUT_SEC )); then
      echo " TIMEOUT" >&2
      return 1
    fi
    echo -n "."
    sleep 5
  done
}

wait_one "${SITE_A_HOST}" site-a
wait_one "${SITE_B_HOST}" site-b
echo "Both VMs reachable."
