#!/usr/bin/env bash
# Run on a guest (or via ssh) to finish packages/firewall/chrony after cloud-init.
# Usage on host: ./scripts/bootstrap-vm.sh site-a|site-b
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/config/lab.env"

TARGET="${1:-}"
SSH_USER="${SSH_USER:-admin}"
SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)

case "${TARGET}" in
  site-a|a) HOST="${SITE_A_HOST}" ;;
  site-b|b) HOST="${SITE_B_HOST}" ;;
  *)
    echo "Usage: $0 site-a|site-b" >&2
    exit 1
    ;;
esac

remote() {
  ssh "${SSH_OPTS[@]}" "${SSH_USER}@${HOST}" "$@"
}

echo "== bootstrap ${TARGET} (${HOST}) =="
remote 'bash -s' <<'REMOTE'
set -euo pipefail
sudo dnf -y install java-21-openjdk-headless podman postgresql firewalld chrony rsync curl tar openssl jq 2>/dev/null || \
  sudo yum -y install java-21-openjdk-headless podman postgresql firewalld chrony rsync curl tar openssl jq

# Prefer Java 25 when available
if sudo dnf -y install java-25-openjdk-headless 2>/dev/null; then
  echo "Installed java-25-openjdk-headless"
fi

sudo systemctl enable --now chronyd
sudo systemctl enable --now firewalld
for p in 8443 9000 7800 57800 5432; do
  sudo firewall-cmd --permanent --add-port=${p}/tcp || true
done
sudo firewall-cmd --reload || true
sudo mkdir -p /opt/keycloak /opt/rhbk-lab
sudo chown -R "$(id -un):$(id -gn)" /opt/keycloak /opt/rhbk-lab
java -version 2>&1 | head -1
chronyc tracking | head -5 || true
REMOTE

echo "Bootstrap done for ${TARGET}."
