#!/usr/bin/env bash
# Create test-realm / client-0 / user-0 for keycloak-benchmark via kcadm on Site A.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"
# shellcheck disable=SC1091
source "${ROOT}/secrets/keycloak-admin.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
REALM="${REALM:-test-realm}"
CLIENT_ID="${CLIENT_ID:-client-0}"
CLIENT_SECRET="${CLIENT_SECRET:-client-0-secret}"
USER_NAME="${USER_NAME:-user-0}"
USER_PASSWORD="${USER_PASSWORD:-user-0-password}"

# Ensure lab truststore exists
if [[ ! -f "${ROOT}/secrets/lab-truststore.jks" ]]; then
  keytool -importcert -noprompt -alias auth.lan.local \
    -file "${ROOT}/secrets/tls.crt" \
    -keystore "${ROOT}/secrets/lab-truststore.jks" \
    -storepass changeit
fi
scp "${SSH_OPTS[@]}" "${ROOT}/secrets/lab-truststore.jks" \
  "${SSH_USER}@${SITE_A_HOST}:/opt/rhbk-lab/secrets/lab-truststore.jks"

ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_A_HOST}" \
  KEYCLOAK_ADMIN="${KEYCLOAK_ADMIN}" \
  KEYCLOAK_ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD}" \
  REALM="${REALM}" CLIENT_ID="${CLIENT_ID}" CLIENT_SECRET="${CLIENT_SECRET}" \
  USER_NAME="${USER_NAME}" USER_PASSWORD="${USER_PASSWORD}" \
  bash -s <<'REMOTE'
set -euo pipefail
KC=/opt/keycloak
export PATH="/opt/java/jdk-17/bin:${PATH}"
CFG=/tmp/kcadm.config
rm -f "${CFG}"

grep -q auth.lan.local /etc/hosts || echo "127.0.0.1 auth.lan.local" | sudo tee -a /etc/hosts >/dev/null

"${KC}/bin/kcadm.sh" config truststore --trustpass changeit /opt/rhbk-lab/secrets/lab-truststore.jks --config "${CFG}"
"${KC}/bin/kcadm.sh" config credentials \
  --server https://auth.lan.local:8443 \
  --realm master \
  --user "${KEYCLOAK_ADMIN}" \
  --password "${KEYCLOAK_ADMIN_PASSWORD}" \
  --config "${CFG}"

if ! "${KC}/bin/kcadm.sh" get "realms/${REALM}" --config "${CFG}" >/dev/null 2>&1; then
  "${KC}/bin/kcadm.sh" create realms -s "realm=${REALM}" -s enabled=true --config "${CFG}"
  echo "Created realm ${REALM}"
else
  echo "Realm ${REALM} exists"
fi

CID=$("${KC}/bin/kcadm.sh" get clients -r "${REALM}" -q "clientId=${CLIENT_ID}" --fields id,clientId --config "${CFG}" 2>/dev/null \
  | sed -n 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1 || true)
if [[ -z "${CID}" ]]; then
  "${KC}/bin/kcadm.sh" create clients -r "${REALM}" \
    -s "clientId=${CLIENT_ID}" -s enabled=true \
    -s clientAuthenticatorType=client-secret -s "secret=${CLIENT_SECRET}" \
    -s 'redirectUris=["*"]' -s publicClient=false \
    -s directAccessGrantsEnabled=true -s standardFlowEnabled=true \
    -s protocol=openid-connect --config "${CFG}"
  echo "Created client ${CLIENT_ID}"
else
  echo "Client ${CLIENT_ID} exists (${CID})"
fi

UIDX=$("${KC}/bin/kcadm.sh" get users -r "${REALM}" -q "username=${USER_NAME}" --fields id,username --config "${CFG}" 2>/dev/null \
  | sed -n 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1 || true)
if [[ -z "${UIDX}" ]]; then
  "${KC}/bin/kcadm.sh" create users -r "${REALM}" \
    -s "username=${USER_NAME}" -s enabled=true \
    -s firstName=Bench -s lastName=User \
    -s "email=${USER_NAME}@example.com" --config "${CFG}"
  "${KC}/bin/kcadm.sh" set-password -r "${REALM}" \
    --username "${USER_NAME}" --new-password "${USER_PASSWORD}" --config "${CFG}"
  echo "Created user ${USER_NAME}"
else
  echo "User ${USER_NAME} exists"
fi

echo "Benchmark realm ready: ${REALM} / ${CLIENT_ID} / ${USER_NAME}"
REMOTE
