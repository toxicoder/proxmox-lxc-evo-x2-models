#!/usr/bin/env bash
# Create (or update) an LXC with Strix Halo iGPU device passthrough (/dev/kfd + /dev/dri).
# Mounts a Proxmox-managed shared models directory that can be used by multiple containers.
# Idempotent. Fully safe under `set -u` even when piped to bash.
set -euo pipefail

log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
log_warn()  { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
log_error() { echo -e "\033[0;31m[ERROR]\033[0m $*" >&2; }
die()       { log_error "$*"; exit 1; }

require_root() {
  [[ $EUID -eq 0 ]] || die "This script must be run as root."
}

if [[ -n "${BASH_SOURCE[0]+x}" && -n "${BASH_SOURCE[0]}" ]]; then
  _script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -f "${_script_dir}/lib/common.sh" ]]; then
    # shellcheck source=lib/common.sh
    source "${_script_dir}/lib/common.sh"
  fi
  unset _script_dir
fi

require_root

CTID="${1:?Usage: $0 <CTID> [STORAGE]}"
STORAGE="${2:-local-lvm}"
TEMPLATE_NAME="ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
HOSTNAME="evo-x2-llama"
CONF="/etc/pve/lxc/${CTID}.conf"

# Proxmox-managed shared models directory (lives under standard local storage path)
# Can be bind-mounted into any number of containers simultaneously.
MODELS_HOST_DIR="/var/lib/vz/evo-x2-models"

log "Configuring LXC ${CTID} for EVO-X2 (storage=${STORAGE})"

# Ensure the shared models directory exists and is writable by unprivileged containers
mkdir -p "${MODELS_HOST_DIR}"
# World-writable so unprivileged container root (mapped uid) can write
chmod 1777 "${MODELS_HOST_DIR}"
log_ok "Shared models directory ready (1777): ${MODELS_HOST_DIR}"

# Ensure template is downloaded
if ! pveam list local | grep -q "${TEMPLATE_NAME}"; then
  log "Template ${TEMPLATE_NAME} not present locally. Downloading now..."
  pveam update || log_warn "pveam update returned non-zero (continuing)"
  if pveam download local "${TEMPLATE_NAME}"; then
    log_ok "Template downloaded successfully."
  else
    die "Failed to download template. Try manually: pveam download local ${TEMPLATE_NAME}"
  fi
else
  log_ok "Template ${TEMPLATE_NAME} already present."
fi

if pct status "${CTID}" >/dev/null 2>&1; then
  log "Container ${CTID} already exists. Updating configuration only."
else
  log "Creating new container ${CTID}..."
  pct create "${CTID}" "local:vztmpl/${TEMPLATE_NAME}" \
    --storage "${STORAGE}" \
    --hostname "${HOSTNAME}" \
    --cores 16 \
    --memory 110000 \
    --swap 0 \
    --rootfs "${STORAGE}:64" \
    --net0 name=eth0,bridge=vmbr0,ip=dhcp \
    --features nesting=1 \
    --unprivileged 1 \
    --ostype ubuntu \
    || die "pct create failed"
  log_ok "Container created."
fi

log "Setting iGPU device passthrough (/dev/kfd + /dev/dri)..."

# Clear previous dev entries
for i in $(seq 0 15); do
  pct set "${CTID}" --delete "dev${i}" 2>/dev/null || true
done

idx=0
add_dev() {
  local path="$1"
  local gid="${2:-993}"
  if [[ -e "${path}" ]]; then
    log "  Mapping ${path} -> dev${idx} (gid=${gid})"
    pct set "${CTID}" --dev${idx} path="${path}",mode=0666,gid="${gid}"
    ((idx++))
  else
    log_warn "  Skipping ${path} (does not exist)"
  fi
}

add_dev /dev/dri/renderD128 993
add_dev /dev/kfd 993
add_dev /dev/dri/card0 993

if [[ $idx -eq 0 ]]; then
  die "No AMD device nodes were found. Is the iGPU visible on the host?"
fi

log_ok "Mapped ${idx} device node(s)."

# Mount the shared models directory into the container at /models
# This is a Proxmox mp (mount point) and can be added to any number of containers.
log "Configuring shared models mount point..."
pct set "${CTID}" --mp0 "${MODELS_HOST_DIR},mp=/models" || log_warn "Failed to set mp0 (may already exist)"

# cgroup2 allow rules for AMD devices (render + kfd)
log "Adding cgroup2 device allow rules to ${CONF}..."
{
  echo "lxc.cgroup2.devices.allow: c 226:* rwm"   # drm
  echo "lxc.cgroup2.devices.allow: c 509:* rwm"   # kfd (common)
  echo "lxc.apparmor.profile: unconfined"
} >> "${CONF}"

# Deduplicate
sort -u "${CONF}" -o "${CONF}"

log_ok "cgroup rules written."

STATUS=$(pct status "${CTID}" | awk '{print $2}')
if [[ "${STATUS}" != "running" ]]; then
  log "Starting container..."
  pct start "${CTID}" || die "Failed to start container"
else
  log "Container already running. Restart recommended after config change."
fi

log_ok "LXC ${CTID} is ready."
log "Shared models directory (host): ${MODELS_HOST_DIR}"
log "Visible inside container at: /models"
log "This directory can be mounted into multiple containers simultaneously."
log "Enter with: pct enter ${CTID}"
log "Then continue with container setup scripts (see README)."
