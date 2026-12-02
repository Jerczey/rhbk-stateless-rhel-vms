#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/keycloak/_common.sh"
load_lab_env
start_keycloak "${SITE_B_CLUSTER_NAME}" "${SITE_B_KC_HTTPS_PORT}" "${SITE_B_KC_MGMT_PORT}"
