#!/usr/bin/env bash
# Stage Java + Postgres image onto unsubscribed RHEL guests (no dnf repos).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"
# shellcheck disable=SC1091
source "${ROOT}/secrets/postgres.env"

SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)
JAVA_SRC="${JAVA_PORTABLE_SRC:-/home/jgodoy/Desktop/yes/crc/java-17-openjdk-17.0.15.0.6-1.portable.jdk.el.x86_64}"
JAVA_REMOTE="${JAVA_REMOTE:-/opt/java/jdk-17}"
IMG_TAR="${ROOT}/downloads/postgresql-16.tar"

if [[ ! -x "${JAVA_SRC}/bin/java" ]]; then
  echo "Portable JDK missing: ${JAVA_SRC}" >&2
  exit 1
fi

if [[ ! -f "${IMG_TAR}" ]]; then
  echo "Saving ${POSTGRES_IMAGE} → ${IMG_TAR}"
  mkdir -p "${ROOT}/downloads"
  podman pull "${POSTGRES_IMAGE}"
  podman save -o "${IMG_TAR}" "${POSTGRES_IMAGE}"
fi

stage_one() {
  local host="$1"
  local label="$2"
  echo "== stage deps → ${label} (${host}) =="
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "sudo mkdir -p /opt/java /opt/keycloak /opt/rhbk-lab ${JAVA_REMOTE} && sudo chown -R ${SSH_USER}:${SSH_USER} /opt/java /opt/keycloak /opt/rhbk-lab"
  rsync -az --delete -e "ssh ${SSH_OPTS[*]}" "${JAVA_SRC}/" "${SSH_USER}@${host}:${JAVA_REMOTE}/"
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "${JAVA_REMOTE}/bin/java -version"

  echo "  Loading Postgres image (may take a minute)..."
  # stream save → load to avoid huge temp on guest disk twice
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "podman load" < "${IMG_TAR}"
  # Copy registry auth if present (optional future pulls)
  if [[ -f "${HOME}/.config/containers/auth.json" ]]; then
    ssh "${SSH_OPTS[@]}" "${SSH_USER}@${host}" "mkdir -p ~/.config/containers"
    scp "${SSH_OPTS[@]}" "${HOME}/.config/containers/auth.json" \
      "${SSH_USER}@${host}:.config/containers/auth.json" >/dev/null
  fi
}

stage_one "${SITE_A_HOST}" site-a
stage_one "${SITE_B_HOST}" site-b

# Point lab.env JAVA_HOME at portable JDK for guest start scripts
if ! grep -q 'JAVA_HOME=/opt/java/jdk-17' "${ROOT}/config/lab.env"; then
  sed -i 's|^JAVA_HOME=.*|JAVA_HOME=/opt/java/jdk-17|' "${ROOT}/config/lab.env"
fi
echo "JAVA_HOME set to /opt/java/jdk-17 in config/lab.env"
echo "Guest deps staged."
