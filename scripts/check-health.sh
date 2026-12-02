#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"

ok() { printf '  OK  %s\n' "$*"; }
bad() { printf ' FAIL %s\n' "$*"; }

echo "== Keycloak management /health/ready =="
for label_host_port in \
  "site-a ${SITE_A_HOST} ${SITE_A_KC_MGMT_PORT}" \
  "site-b ${SITE_B_HOST} ${SITE_B_KC_MGMT_PORT}"
do
  set -- ${label_host_port}
  label=$1; host=$2; port=$3
  code=$(curl -sk -o /tmp/kc-ready-"${label}".json -w '%{http_code}' \
    "https://${host}:${port}/health/ready" || true)
  if [[ "${code}" == "200" ]]; then
    ok "${label} ${host}:${port} → ${code}"
  else
    bad "${label} ${host}:${port} → ${code}"
  fi
done

echo
echo "== Per-site Keycloak /lb-check (HTTPS app port) =="
for label_host_port in \
  "site-a ${SITE_A_HOST} ${SITE_A_KC_HTTPS_PORT}" \
  "site-b ${SITE_B_HOST} ${SITE_B_KC_HTTPS_PORT}"
do
  set -- ${label_host_port}
  label=$1; host=$2; port=$3
  body=$(curl -sk "https://${host}:${port}/lb-check" || true)
  if [[ "${body}" == *UP* ]]; then
    ok "${label} → ${body}"
  else
    bad "${label} → ${body:-<empty>}"
  fi
done

echo
echo "== HAProxy frontend /lb-check =="
body=$(curl -sk "https://${PUBLIC_HOSTNAME}:${LB_HTTPS_PORT}/lb-check" || true)
if [[ "${body}" == *UP* ]]; then
  ok "LB ${PUBLIC_HOSTNAME}:${LB_HTTPS_PORT} → ${body}"
else
  bad "LB ${PUBLIC_HOSTNAME}:${LB_HTTPS_PORT} → ${body:-<empty>}"
fi

echo
echo "== OIDC issuer (must match on both sites) =="
for label_host_port in \
  "site-a ${SITE_A_HOST} ${SITE_A_KC_HTTPS_PORT}" \
  "site-b ${SITE_B_HOST} ${SITE_B_KC_HTTPS_PORT}"
do
  set -- ${label_host_port}
  label=$1; host=$2; port=$3
  issuer=$(curl -sk "https://${host}:${port}/realms/master/.well-known/openid-configuration" \
    | sed -n 's/.*"issuer"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
  echo "  ${label}: ${issuer:-<unreachable>}"
done
