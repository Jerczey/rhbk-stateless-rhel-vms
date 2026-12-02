#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [[ -f "${ROOT}/config/lab.env" ]]; then
  # shellcheck disable=SC1091
  source "${ROOT}/config/lab.env"
fi
KC_VERSION="${KC_VERSION:-26.8.2}"
KC_DOWNLOAD_URL="${KC_DOWNLOAD_URL:-https://github.com/keycloak/keycloak/releases/download/${KC_VERSION}/keycloak-${KC_VERSION}.tar.gz}"

DEST="${ROOT}/downloads"
mkdir -p "${DEST}"
ARCHIVE="${DEST}/keycloak-${KC_VERSION}.tar.gz"
DIR="${DEST}/keycloak-${KC_VERSION}"

if [[ -x "${DIR}/bin/kc.sh" ]]; then
  echo "Already present: ${DIR}"
  exit 0
fi

echo "Downloading ${KC_DOWNLOAD_URL}"
curl -fL --retry 3 -o "${ARCHIVE}" "${KC_DOWNLOAD_URL}"
tar -xzf "${ARCHIVE}" -C "${DEST}"
echo "Unpacked to ${DIR}"
echo "Copy/rsync to each RHEL VM as KC_HOME=/opt/keycloak (or leave downloads/ and set KC_HOME in lab.env)."
