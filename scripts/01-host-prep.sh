#!/usr/bin/env bash
# Host preparation for Strix Halo / EVO-X2 iGPU under Proxmox.
# Idempotent. Checks amdgpu, suggests GTT / VGM settings.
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

log "Preparing host for Strix Halo (gfx1151) iGPU..."

# Ensure amdgpu is loaded
if ! lsmod | grep -q amdgpu; then
  log "Loading amdgpu module..."
  modprobe amdgpu || log_warn "modprobe amdgpu returned non-zero (may already be handled by kernel)"
else
  log_ok "amdgpu module already loaded."
fi

# Check for render node and kfd
if [[ -e /dev/dri/renderD128 ]]; then
  log_ok "Found /dev/dri/renderD128"
else
  log_warn "No /dev/dri/renderD128 found. Is the iGPU visible?"
fi

if [[ -e /dev/kfd ]]; then
  log_ok "Found /dev/kfd (required for ROCm/HIP)"
else
  log_warn "No /dev/kfd found. ROCm will not work until this appears."
fi

# Suggest GTT / VGM notes
log "Note: For best results on 128 GB EVO-X2, use a small BIOS UMA Frame Buffer"
log "and raise the dynamic TTM limit. Run:"
log "  sudo ./scripts/00-set-ttm-limit.sh 100"
log "See docs/setup.md for the full procedure."

log_ok "Host preparation complete."
