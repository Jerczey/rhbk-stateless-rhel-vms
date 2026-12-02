#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME=kc-rhel-haproxy-lb
source "${ROOT}/config/lab.env"
if [[ ! -f "${ROOT}/secrets/tls.crt" || ! -f "${ROOT}/secrets/tls.key" ]]; then
  bash "${ROOT}/scripts/gen-tls.sh"
fi
cat "${ROOT}/secrets/tls.crt" "${ROOT}/secrets/tls.key" > "${ROOT}/secrets/keycloak.pem"
chmod 644 "${ROOT}/secrets/keycloak.pem"
CFG_OUT="${ROOT}/lb/haproxy.cfg"
sed \
  -e "s|__SITE_A_HOST__|${SITE_A_HOST}|g" \
  -e "s|__SITE_A_KC_HTTPS_PORT__|${SITE_A_KC_HTTPS_PORT}|g" \
  -e "s|__SITE_B_HOST__|${SITE_B_HOST}|g" \
  -e "s|__SITE_B_KC_HTTPS_PORT__|${SITE_B_KC_HTTPS_PORT}|g" \
  -e "s|__PUBLIC_HOSTNAME__|${PUBLIC_HOSTNAME}|g" \
  -e "s|__LB_HTTPS_PORT__|${LB_HTTPS_PORT}|g" \
  "${ROOT}/lb/haproxy.cfg.template" > "${CFG_OUT}"

podman rm -f "${NAME}" >/dev/null 2>&1 || true
podman run -d --name "${NAME}" --restart=unless-stopped \
  --network=host \
  --security-opt label=disable \
  -v "${CFG_OUT}:/usr/local/etc/haproxy/haproxy.cfg:ro" \
  -v "${ROOT}/secrets/keycloak.pem:/etc/haproxy/certs/keycloak.pem:ro" \
  registry.access.redhat.com/hi/haproxy:latest

echo "HAProxy listening on https://${PUBLIC_HOSTNAME}:${LB_HTTPS_PORT}"
