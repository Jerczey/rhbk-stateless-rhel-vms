#!/usr/bin/env bash
# Ensure the libvirt NAT "default" network (192.168.122.0/24) exists and is active.
# Always use the system URI so VMs attach to virbr0 (not qemu:///session).
set -euo pipefail

export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
SRC="${LIBVIRT_DEFAULT_XML:-/usr/share/libvirt/networks/default.xml}"

if ! command -v virsh >/dev/null 2>&1; then
  echo "virsh not found" >&2
  exit 1
fi

if ! virsh net-info default &>/dev/null; then
  if [[ ! -f "${SRC}" ]]; then
    echo "Missing ${SRC}; cannot define default network." >&2
    exit 1
  fi
  echo "Defining libvirt network 'default' from ${SRC}"
  virsh net-define "${SRC}"
fi

virsh net-autostart default >/dev/null || true
STATE=$(virsh net-info default | awk '/^Active:/{print $2}')
if [[ "${STATE}" != "yes" ]]; then
  echo "Starting libvirt network 'default'"
  virsh net-start default
fi

# Bridge may show "DOWN"/NO-CARRIER until a guest attaches — ping gateway to verify
if ! ping -c1 -W1 192.168.122.1 >/dev/null 2>&1; then
  echo "WARN: 192.168.122.1 not reachable; check virbr0 / libvirt default network." >&2
fi

virsh net-dhcp-leases default 2>/dev/null || true
echo "Libvirt default network is active (virbr0 / 192.168.122.0/24)."
