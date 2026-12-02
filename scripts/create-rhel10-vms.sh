#!/usr/bin/env bash
# Create two RHEL 10 libvirt VMs (kc-site-a, kc-site-b) from the golden qcow2 + cloud-init.
# Defaults: 2 vCPU, 4 GiB RAM, NAT on libvirt "default", 40G overlay disks.
#
# Env overrides:
#   BASE_QCOW, RAM_MB, VCPUS, DISK_SIZE, LAB_DISK_DIR, FORCE=true
#
# Usage:
#   ./scripts/create-rhel10-vms.sh
#   FORCE=true ./scripts/create-rhel10-vms.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"
FORCE="${FORCE:-false}"
if [[ "${1:-}" == "--force" ]]; then
  FORCE=true
fi

BASE_QCOW="${BASE_QCOW:-/home/jgodoy/Desktop/yes/crc/zookeeper_KRaft_migration/RHEL10/artifacts/rhel-10.1-x86_64-kvm.qcow2}"
USER_DATA_SRC="${USER_DATA_SRC:-${ROOT}/cloud-init/user-data}"
RAM_MB="${RAM_MB:-4096}"
VCPUS="${VCPUS:-2}"
# Hotplug headroom for CPU matrix (2 → 4 → 8 without recreate)
VCPUS_MAX="${VCPUS_MAX:-8}"
DISK_SIZE="${DISK_SIZE:-40G}"
LAB_DISK_DIR="${LAB_DISK_DIR:-${ROOT}/artifacts/lab}"
SEED_WORK="${ROOT}/build/lab-cloudinit"
NETWORK="${LIBVIRT_NETWORK:-default}"

# Fixed MACs → static DHCP on 192.168.122.10 / .11
declare -A VM_MAC=(
  [kc-site-a]=52:54:00:a0:0a:01
  [kc-site-b]=52:54:00:a0:0b:02
)

declare -A VM_IP=(
  [kc-site-a]=192.168.122.10
  [kc-site-b]=192.168.122.11
)

VMS=(kc-site-a kc-site-b)

if [[ ! -f "${BASE_QCOW}" ]]; then
  echo "Base image missing: ${BASE_QCOW}" >&2
  exit 1
fi
if [[ ! -f "${USER_DATA_SRC}" ]]; then
  echo "user-data missing: ${USER_DATA_SRC}" >&2
  exit 1
fi

bash "${ROOT}/scripts/ensure-libvirt-default-net.sh"

# Install / refresh static DHCP hosts for predictable IPs
for vm in "${VMS[@]}"; do
  mac="${VM_MAC[$vm]}"
  ip="${VM_IP[$vm]}"
  virsh net-update "${NETWORK}" delete ip-dhcp-host \
    "<host mac='${mac}'/>" --live --config 2>/dev/null || true
  virsh net-update "${NETWORK}" add ip-dhcp-host \
    "<host mac='${mac}' name='${vm}' ip='${ip}'/>" --live --config
done

build_seed_iso() {
  local work="$1"
  local outiso="$2"
  mkdir -p "${work}"
  if command -v genisoimage >/dev/null 2>&1; then
    genisoimage -output "${outiso}" -volid cidata -joliet -rock \
      "${work}/user-data" "${work}/meta-data" >/dev/null 2>&1
  elif command -v xorriso >/dev/null 2>&1; then
    ( cd "${work}" && xorriso -as mkisofs -output "${outiso}" -volid cidata -J -r user-data meta-data )
  else
    echo "Install genisoimage or xorriso." >&2
    exit 1
  fi
}

remove_domain_if_force() {
  local name="$1"
  if ! virsh dominfo "${name}" &>/dev/null; then
    return 0
  fi
  if [[ "${FORCE}" != true ]]; then
    echo "Domain already exists: ${name}. Re-run with --force or FORCE=true." >&2
    return 1
  fi
  virsh destroy "${name}" 2>/dev/null || true
  virsh undefine "${name}" --nvram --remove-all-storage 2>/dev/null || \
    virsh undefine "${name}" --nvram 2>/dev/null || \
    virsh undefine "${name}" 2>/dev/null || true
}

mkdir -p "${LAB_DISK_DIR}" "${SEED_WORK}"

echo "Base: ${BASE_QCOW}"
echo "Creating VMs: ${VMS[*]} (${VCPUS} vCPU, ${RAM_MB} MiB, disk ${DISK_SIZE})"
echo ""

for vm in "${VMS[@]}"; do
  disk="${LAB_DISK_DIR}/${vm}.qcow2"
  work="${SEED_WORK}/${vm}"
  seed="${SEED_WORK}/cloud-init-${vm}.iso"
  mac="${VM_MAC[$vm]}"

  remove_domain_if_force "${vm}" || exit 1

  if [[ -f "${disk}" && "${FORCE}" != true ]]; then
    echo "Disk already exists: ${disk}. Delete it or use --force." >&2
    exit 1
  fi
  rm -f "${disk}" "${seed}"
  rm -rf "${work}"
  mkdir -p "${work}"

  cat > "${work}/meta-data" <<EOF
instance-id: ${vm}-$(date +%s)
local-hostname: ${vm}
EOF
  cp -a "${USER_DATA_SRC}" "${work}/user-data"

  echo "Building seed ISO for ${vm}..."
  build_seed_iso "${work}" "${seed}"

  echo "Creating overlay disk ${disk} (${DISK_SIZE})..."
  qemu-img create -f qcow2 -F qcow2 -b "${BASE_QCOW}" "${disk}" "${DISK_SIZE}"

  echo "virt-install ${vm} (mac=${mac})..."
  virt-install \
    --memory "${RAM_MB}" \
    --vcpus "${VCPUS},maxvcpus=${VCPUS_MAX}" \
    --name "${vm}" \
    --disk "path=${disk},device=disk,bus=virtio,format=qcow2" \
    --disk "path=${seed},device=cdrom" \
    --network "network=${NETWORK},mac=${mac},model=virtio" \
    --os-variant "rhel10.0" \
    --virt-type kvm \
    --graphics none \
    --import \
    --noautoconsole

  echo "Started ${vm}"
  echo ""
done

cat <<EOF
Done.
  kc-site-a → ${VM_IP[kc-site-a]}  (mac ${VM_MAC[kc-site-a]})
  kc-site-b → ${VM_IP[kc-site-b]}  (mac ${VM_MAC[kc-site-b]})

Wait for cloud-init (~2–5 min), then:
  ./scripts/wait-for-vms.sh
  ssh admin@192.168.122.10
EOF
