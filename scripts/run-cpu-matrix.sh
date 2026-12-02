#!/usr/bin/env bash
# Run keycloak-benchmark at the current vCPU size (or resize first).
# Usage:
#   ./scripts/run-cpu-matrix.sh              # current size only
#   ./scripts/run-cpu-matrix.sh 2 4          # resize+run for each
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"
# shellcheck disable=SC1091
source "${ROOT}/secrets/keycloak-admin.env"

export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
KCB_HOME="${KCB_HOME:-/home/jgodoy/Desktop/yes/crc/keycloak-benchmark/benchmark/target/keycloak-benchmark-999.0.0-SNAPSHOT}"
KCB_BIN="${KCB_HOME}/bin"
RESULTS_ROOT="${RESULTS_ROOT:-${ROOT}/benchmark-results}"
SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)

SCENARIO="${SCENARIO:-AuthorizationCode}"
CONCURRENT="${CONCURRENT:-100}"
MEASUREMENT="${MEASUREMENT:-60}"
REALM="${REALM:-test-realm}"
CLIENT_ID="${CLIENT_ID:-client-0}"
CLIENT_SECRET="${CLIENT_SECRET:-client-0-secret}"
BENCH_USER="${BENCH_USER:-user-0}"
BENCH_PASSWORD="${BENCH_PASSWORD:-user-0-password}"
SERVER_URL="${SERVER_URL:-https://auth.lan.local:8443/}"

case "${SCENARIO}" in
  AuthorizationCode) SCENARIO_CLASS="keycloak.scenario.authentication.AuthorizationCode" ;;
  LoginUserPassword) SCENARIO_CLASS="keycloak.scenario.authentication.LoginUserPassword" ;;
  ClientSecret) SCENARIO_CLASS="keycloak.scenario.authentication.ClientSecret" ;;
  *) echo "Unknown SCENARIO=${SCENARIO}" >&2; exit 1 ;;
esac

if [[ ! -x "${KCB_BIN}/kcb.sh" ]]; then
  echo "kcb.sh not found at ${KCB_BIN}/kcb.sh" >&2
  exit 1
fi

ensure_tunnels() {
  if [[ "${DB_VIA_TUNNEL:-0}" == "1" ]]; then
    bash "${ROOT}/scripts/ensure-db-tunnels.sh" || true
  fi
}

restart_keycloak() {
  echo "Restarting Keycloak on both sites..."
  ensure_tunnels
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_A_HOST}" 'pkill -9 -f QuarkusEntryPoint || true; sleep 2; mkdir -p /tmp/kc-logs; setsid bash -c "cd /opt/rhbk-lab && exec bash keycloak/site-a/start-keycloak.sh" >/tmp/kc-logs/site-a.log 2>&1 </dev/null &'
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_B_HOST}" 'pkill -9 -f QuarkusEntryPoint || true; sleep 2; mkdir -p /tmp/kc-logs; setsid bash -c "cd /opt/rhbk-lab && exec bash keycloak/site-b/start-keycloak.sh" >/tmp/kc-logs/site-b.log 2>&1 </dev/null &'
  for i in $(seq 1 90); do
    a=$(curl -sk --max-time 2 "https://${SITE_A_HOST}:8443/lb-check" || true)
    b=$(curl -sk --max-time 2 "https://${SITE_B_HOST}:8443/lb-check" || true)
    if [[ "${a}" == *UP* && "${b}" == *UP* ]]; then
      echo "Keycloak UP"
      # Refresh HAProxy so it re-learns backends after restart
      if podman ps --format '{{.Names}}' | grep -qx kc-rhel-haproxy-lb; then
        podman kill -s HUP kc-rhel-haproxy-lb >/dev/null 2>&1 || true
      fi
      return 0
    fi
    sleep 5
  done
  echo "WARN: Keycloak not fully UP after restart" >&2
}

run_one() {
  local vcpus="$1"
  local stamp
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  local run_dir="${RESULTS_ROOT}/vcpu${vcpus}-${SCENARIO}-c${CONCURRENT}-${stamp}"
  mkdir -p "${run_dir}"

  echo "=== Benchmark vCPU=${vcpus} concurrent=${CONCURRENT} measurement=${MEASUREMENT}s ==="
  echo "results=${run_dir}"
  {
    echo "vcpus=${vcpus}"
    echo "scenario=${SCENARIO_CLASS}"
    echo "concurrent=${CONCURRENT}"
    echo "measurement=${MEASUREMENT}"
    echo "server=${SERVER_URL}"
    echo "baseline_target_rps=240"
    virsh vcpucount kc-site-a || true
    virsh vcpucount kc-site-b || true
  } > "${run_dir}/meta.txt"

  cd "${KCB_BIN}"
  set +e
  ./kcb.sh \
    --scenario="${SCENARIO_CLASS}" \
    --server-url="${SERVER_URL}" \
    --realm-name="${REALM}" \
    --concurrent-users="${CONCURRENT}" \
    --measurement="${MEASUREMENT}" \
    --client-id="${CLIENT_ID}" \
    --client-secret="${CLIENT_SECRET}" \
    --username="${BENCH_USER}" \
    --user-password="${BENCH_PASSWORD}" \
    --client-redirect-uri="http://127.0.0.1:8080" \
    2>&1 | tee "${run_dir}/kcb.log"
  local rc=${PIPESTATUS[0]}
  set -e

  LATEST=$(ls -td "${KCB_HOME}"/results/*/ 2>/dev/null | head -1 || true)
  if [[ -n "${LATEST}" ]]; then
    cp -a "${LATEST}" "${run_dir}/gatling-report" 2>/dev/null || true
    if [[ -f "${LATEST}/js/stats.json" ]]; then
      if command -v jq >/dev/null 2>&1; then
        jq '.stats | {
          meanResponseTime: .meanResponseTime.total,
          meanNumberOfRequestsPerSecond: .meanNumberOfRequestsPerSecond.total,
          numberOfRequests: .numberOfRequests.total,
          ok: .numberOfRequests.ok,
          ko: .numberOfRequests.ko
        }' "${LATEST}/js/stats.json" > "${run_dir}/stats-summary.json"
      else
        cp "${LATEST}/js/stats.json" "${run_dir}/stats.json"
      fi
    fi
  fi
  echo "Finished vCPU=${vcpus} rc=${rc} → ${run_dir}"
  [[ -f "${run_dir}/stats-summary.json" ]] && cat "${run_dir}/stats-summary.json"
}

SIZES=("$@")
if [[ ${#SIZES[@]} -eq 0 ]]; then
  CUR=$(virsh vcpucount kc-site-a --live --current 2>/dev/null | awk '{print $1; exit}' || echo unknown)
  run_one "${CUR}"
  exit 0
fi

ensure_tunnels

for n in "${SIZES[@]}"; do
  echo "Resizing to ${n} vCPUs..."
  # Stop Keycloak before resize for clean live/config update
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_A_HOST}" 'pkill -f QuarkusEntryPoint >/dev/null 2>&1 || true'
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SITE_B_HOST}" 'pkill -f QuarkusEntryPoint >/dev/null 2>&1 || true'
  sleep 3
  bash "${ROOT}/scripts/resize-vcpus.sh" "${n}" || true
  sleep 5
  restart_keycloak
  run_one "${n}"
done


echo "CPU matrix complete. Summaries under ${RESULTS_ROOT}/"
find "${RESULTS_ROOT}" -name stats-summary.json | sort | while read -r f; do
  echo "== ${f} =="
  cat "${f}"
done
