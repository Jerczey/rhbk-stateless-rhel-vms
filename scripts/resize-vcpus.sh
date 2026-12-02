#!/usr/bin/env bash
# Resize vCPUs on kc-site-a / kc-site-b (config + live when possible).
# Usage: ./scripts/resize-vcpus.sh <vcpus>
# Example: ./scripts/resize-vcpus.sh 4
set -euo pipefail

export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
VCPUS="${1:-}"
if [[ -z "${VCPUS}" || ! "${VCPUS}" =~ ^[0-9]+$ ]]; then
  echo "Usage: $0 <vcpus>" >&2
  exit 1
fi

VMS=(kc-site-a kc-site-b)
# Optional: only resize listed VMs via VMS="kc-site-a" env
if [[ -n "${VMS_OVERRIDE:-}" ]]; then
  # shellcheck disable=SC2206
  VMS=(${VMS_OVERRIDE})
fi

for vm in "${VMS[@]}"; do
  if ! virsh dominfo "${vm}" &>/dev/null; then
    echo "Skip missing domain: ${vm}" >&2
    continue
  fi
  echo "Setting ${vm} → ${VCPUS} vCPUs (config)"
  # Raise maximum first when growing; ignore benign failures when already sized
  virsh setvcpus "${vm}" "${VCPUS}" --config --maximum 2>/dev/null || true
  virsh setvcpus "${vm}" "${VCPUS}" --config 2>/dev/null || true

  STATE=$(virsh domstate "${vm}" 2>/dev/null || echo shut)
  if [[ "${STATE}" == "running" ]]; then
    echo "  live setvcpus ${vm}"
    if ! virsh setvcpus "${vm}" "${VCPUS}" --live 2>/dev/null; then
      # Live max cannot grow without domain restart (guest reboot is not enough).
      echo "  live resize failed — destroy+start ${vm} to apply new max/current"
      virsh destroy "${vm}" || true
      sleep 1
      virsh start "${vm}" || true
      NEED_WAIT=1
    else
      sleep 2
    fi
  elif [[ "${STATE}" == "shut off" ]]; then
    virsh start "${vm}" || true
    NEED_WAIT=1
  fi
  virsh vcpucount "${vm}" || true
done

if [[ "${NEED_WAIT:-0}" == "1" ]]; then
  echo "Waiting for SSH after domain restart..."
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  bash "${ROOT}/scripts/wait-for-vms.sh" || true
fi

echo "Done. Confirm with: virsh vcpucount kc-site-a; virsh vcpucount kc-site-b"
