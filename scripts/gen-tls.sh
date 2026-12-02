#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"

mkdir -p "${ROOT}/secrets"
CN="${PUBLIC_HOSTNAME}"
SAN="DNS:${PUBLIC_HOSTNAME},IP:${SITE_A_HOST},IP:${SITE_B_HOST}"
if [[ -n "${DB_HOST:-}" && "${DB_HOST}" != "${SITE_A_HOST}" ]]; then
  SAN="${SAN},IP:${DB_HOST}"
fi

openssl req -x509 -nodes -newkey rsa:2048 -days 825 \
  -keyout "${ROOT}/secrets/tls.key" \
  -out "${ROOT}/secrets/tls.crt" \
  -subj "/CN=${CN}/O=Keycloak RHEL Lab" \
  -addext "subjectAltName=${SAN}"

cat "${ROOT}/secrets/tls.crt" "${ROOT}/secrets/tls.key" > "${ROOT}/secrets/keycloak.pem"
chmod 600 "${ROOT}/secrets/tls.key" "${ROOT}/secrets/keycloak.pem"
echo "Wrote secrets/tls.crt secrets/tls.key secrets/keycloak.pem (SAN=${SAN})"
echo "Install the same cert/key on Site A and Site B Keycloak nodes (or share this tree)."
