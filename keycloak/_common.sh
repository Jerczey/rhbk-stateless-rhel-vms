#!/usr/bin/env bash
# Shared helpers for site-a / site-b start scripts. Sourced, not executed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

load_lab_env() {
  if [[ ! -f "${ROOT}/config/lab.env" ]]; then
    echo "Missing ${ROOT}/config/lab.env — copy config/lab.env.example first." >&2
    exit 1
  fi
  # shellcheck disable=SC1091
  source "${ROOT}/config/lab.env"
  if [[ -f "${ROOT}/secrets/keycloak-admin.env" ]]; then
    # shellcheck disable=SC1091
    source "${ROOT}/secrets/keycloak-admin.env"
  else
    echo "Missing ${ROOT}/secrets/keycloak-admin.env — copy secrets/keycloak-admin.env.example first." >&2
    exit 1
  fi
  export KC_DB_USERNAME KC_DB_PASSWORD
  export KEYCLOAK_ADMIN KEYCLOAK_ADMIN_PASSWORD
}

require_java() {
  if [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]]; then
    export PATH="${JAVA_HOME}/bin:${PATH}"
  fi
  if ! command -v java >/dev/null 2>&1; then
    echo "java not found. Install OpenJDK 25 (preferred) or 21 on RHEL and set JAVA_HOME in config/lab.env." >&2
    exit 1
  fi
  java -version 2>&1 | head -n1
}

resolve_kc_home() {
  if [[ -x "${KC_HOME}/bin/kc.sh" ]]; then
    echo "${KC_HOME}"
    return
  fi
  local local_dist="${ROOT}/downloads/keycloak-${KC_VERSION}"
  if [[ -x "${local_dist}/bin/kc.sh" ]]; then
    echo "${local_dist}"
    return
  fi
  echo "Keycloak not found at KC_HOME=${KC_HOME} or ${local_dist}." >&2
  echo "Run ./scripts/download-keycloak.sh or unpack keycloak-${KC_VERSION} to ${KC_HOME}." >&2
  exit 1
}

start_keycloak() {
  local cluster_name="$1"
  local https_port="${2:-8443}"
  local mgmt_port="${3:-9000}"

  load_lab_env
  require_java
  local kc
  kc="$(resolve_kc_home)"

  local cert="${ROOT}/${TLS_CERT}"
  local key="${ROOT}/${TLS_KEY}"
  [[ "${cert}" != /* ]] && cert="${ROOT}/${TLS_CERT}"
  [[ "${key}" != /* ]] && key="${ROOT}/${TLS_KEY}"
  cert="$(readlink -f "${cert}")"
  key="$(readlink -f "${key}")"
  if [[ ! -f "${cert}" || ! -f "${key}" ]]; then
    echo "TLS missing (${cert}, ${key}). Run ./scripts/gen-tls.sh" >&2
    exit 1
  fi

  local hostname_url="${PUBLIC_URL}"
  local db_url="jdbc:postgresql://${DB_HOST}:${DB_PORT}/${DB_NAME}"

  echo "Starting Keycloak ${KC_VERSION}"
  echo "  cluster=${cluster_name}  hostname=${hostname_url}"
  echo "  db=${db_url}  https=${https_port}  management=${mgmt_port}"
  echo "  features=stateless"

  # Lab heap for 4 GiB guests with Postgres on the Fedora host (DB via SSH -R tunnel).
  export JAVA_OPTS_APPEND="${JAVA_OPTS_APPEND:--Xms512m -Xmx1536m}"
  export KC_JAVA_OPTS_APPEND="${KC_JAVA_OPTS_APPEND:-${JAVA_OPTS_APPEND}}"

  local pool_max="${KC_DB_POOL_MAX:-50}"

  # Official bare-metal multi-cluster v2 flags (Keycloak 26.8.x).
  # Sticky sessions are not recommended with stateless.
  # Omit --optimized so a fresh rsync of the dist still boots; run `kc.sh build` later if desired.
  exec "${kc}/bin/kc.sh" start \
    --db="${DB_VENDOR}" \
    --db-url="${db_url}" \
    --db-username="${KC_DB_USERNAME}" \
    --db-password="${KC_DB_PASSWORD}" \
    --db-pool-initial-size="${pool_max}" \
    --db-pool-min-size="${pool_max}" \
    --db-pool-max-size="${pool_max}" \
    --features=stateless \
    --cache-embedded-cluster-name="${cluster_name}" \
    --hostname="${hostname_url}" \
    --https-port="${https_port}" \
    --https-certificate-file="${cert}" \
    --https-certificate-key-file="${key}" \
    --db-tls-mode="${DB_TLS_MODE:-disabled}" \
    --http-management-port="${mgmt_port}" \
    --health-enabled=true \
    --metrics-enabled=true \
    --shutdown-delay=30 \
    --http-max-queued-requests=1000 \
    --log-console-output=json
}
