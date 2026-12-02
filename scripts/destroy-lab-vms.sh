#!/usr/bin/env bash
# Destroy and undefine kc-site-a / kc-site-b lab VMs (keeps golden base qcow2).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
LAB_DISK_DIR="${LAB_DISK_DIR:-${ROOT}/artifacts/lab}"
VMS=(kc-site-a kc-site-b)

for vm in "${VMS[@]}"; do
  if virsh dominfo "${vm}" &>/dev/null; then
    echo "Destroying ${vm}"
    virsh destroy "${vm}" 2>/dev/null || true
    virsh undefine "${vm}" --nvram 2>/dev/null || virsh undefine "${vm}" 2>/dev/null || true
  else
    echo "No domain: ${vm}"
  fi
  rm -f "${LAB_DISK_DIR}/${vm}.qcow2"
done

echo "Lab VMs removed. Golden image untouched."
