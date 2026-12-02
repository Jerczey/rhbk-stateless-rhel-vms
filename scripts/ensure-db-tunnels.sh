#!/usr/bin/env bash
# Open SSH remote-forward tunnels so guests reach host Postgres at 127.0.0.1:5432.
# Required when DB_VIA_TUNNEL=1 (pasta/Netbird blocks guest→virbr0:5432).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
  -o ExitOnForwardFailure=yes -o ServerAliveInterval=30)
DB_LOCAL="${DB_TUNNEL_LOCAL:-127.0.0.1:5432}"

ensure_one() {
  local host="$1"
  local label="$2"
  if ssh "${SSH_OPTS[@]}" -O check "${SSH_USER}@${host}" 2>/dev/null; then
    echo "tunnel ${label}: control socket alive"
  fi
  # Kill stale forwards for this host targeting 5432, then re-open.
  pkill -f "ssh .* -R 5432:.* ${SSH_USER}@${host}" 2>/dev/null || true
  sleep 1
  ssh "${SSH_OPTS[@]}" -f -N -R "5432:${DB_LOCAL}" "${SSH_USER}@${host}"
  # Probe from guest
  if ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "bash -c 'echo > /dev/tcp/127.0.0.1/5432'" 2>/dev/null; then
    echo "tunnel ${label} (${host}): OK → ${DB_LOCAL}"
  else
    echo "WARN: tunnel ${label} (${host}) opened but guest cannot connect to 127.0.0.1:5432" >&2
    return 1
  fi
}

ensure_one "${SITE_A_HOST}" site-a
ensure_one "${SITE_B_HOST}" site-b
