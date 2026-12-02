#!/usr/bin/env bash
# Orchestrate Postgres → Keycloak → HAProxy on the two RHEL VMs + host LB.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"
# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
REMOTE=/opt/rhbk-lab

ssh_a() { ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_A_HOST}" "$@"; }
ssh_b() { ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_B_HOST}" "$@"; }

echo "== 1. Sync lab + Keycloak =="
bash "${ROOT}/scripts/sync-to-vms.sh"

echo "== 2. Bootstrap packages =="
bash "${ROOT}/scripts/bootstrap-vm.sh" site-a
bash "${ROOT}/scripts/bootstrap-vm.sh" site-b

echo "== 3. Registry login hint (Postgres image) =="
echo "If pull fails, on each VM run: podman login registry.redhat.io"

echo "== 4. Postgres primary on Site A =="
ssh_a "cd ${REMOTE} && bash postgres/primary/start-primary.sh"
echo "Waiting for Postgres primary..."
for i in $(seq 1 60); do
  if ssh_a "podman exec kc-pg-primary pg_isready -U ${POSTGRES_USER} -d ${POSTGRES_DB}" 2>/dev/null; then
    break
  fi
  sleep 3
done

echo "== 5. Replication role + slot =="
ssh_a "podman exec -i kc-pg-primary psql -U ${POSTGRES_USER} -d ${POSTGRES_DB}" < "${ROOT}/postgres/primary/init-replication.sql"

echo "== 6. Standby basebackup + start on Site B =="
ssh_b "cd ${REMOTE} && rm -rf postgres/standby/data && bash postgres/standby/configure-standby.sh && bash postgres/standby/start-standby.sh"

echo "== 7. Enable sync replication =="
# enable-sync needs psql on the host reaching PRIMARY_HOST — run via Site A
ssh_a "export PGPASSWORD='${POSTGRES_PASSWORD}'; podman exec -e PGPASSWORD kc-pg-primary psql -U ${POSTGRES_USER} -d ${POSTGRES_DB} -c \"ALTER SYSTEM SET synchronous_standby_names = 'FIRST 1 (${STANDBY_SLOT:-site_b_standby})'; SELECT pg_reload_conf(); SELECT application_name, sync_state, state FROM pg_stat_replication;\""

echo "== 8. Start Keycloak (background via nohup on each VM) =="
ssh_a "cd ${REMOTE} && mkdir -p /tmp/kc-logs && nohup bash keycloak/site-a/start-keycloak.sh > /tmp/kc-logs/site-a.log 2>&1 & echo \$! > /tmp/kc-logs/site-a.pid"
ssh_b "cd ${REMOTE} && mkdir -p /tmp/kc-logs && nohup bash keycloak/site-b/start-keycloak.sh > /tmp/kc-logs/site-b.log 2>&1 & echo \$! > /tmp/kc-logs/site-b.pid"

echo "Waiting for Keycloak /lb-check..."
for label_host in "a:${SITE_A_HOST}" "b:${SITE_B_HOST}"; do
  label=${label_host%%:*}; host=${label_host##*:}
  for i in $(seq 1 90); do
    body=$(curl -sk --max-time 3 "https://${host}:8443/lb-check" || true)
    if [[ "${body}" == *UP* ]]; then
      echo "  site-${label} UP"
      break
    fi
    sleep 5
  done
done

echo "== 9. HAProxy on host =="
# Ensure auth.lan.local resolves for local checks
if ! grep -q 'auth.lan.local' /etc/hosts 2>/dev/null; then
  echo "Add to /etc/hosts (needs sudo): 127.0.0.1 auth.lan.local"
fi
bash "${ROOT}/lb/start-haproxy.sh"

echo "== 10. Health check =="
bash "${ROOT}/scripts/check-health.sh" || true
echo "Bring-up finished."
