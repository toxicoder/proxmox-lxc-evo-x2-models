#!/usr/bin/env bash
# Configure ttm.pages_limit on the Proxmox host for Strix Halo (EVO-X2)
# so the iGPU can dynamically use a large amount of system RAM via GTT.
#
# Usage:
#   sudo ./00-set-ttm-limit.sh [TARGET_GB]
#   sudo ./00-set-ttm-limit.sh --dry-run [TARGET_GB]
#   sudo ./00-set-ttm-limit.sh --verify
#
# Default TARGET_GB is 100 (recommended for 128 GB systems).
#
# Requires: root, Proxmox host (or at least /etc/kernel/cmdline or GRUB).
set -euo pipefail

# shellcheck source=lib/common.sh
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/lib/common.sh" ]]; then
  # shellcheck source=lib/common.sh
  source "${SCRIPT_DIR}/lib/common.sh"
else
  # Minimal fallbacks if common.sh is missing
  log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
  log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
  log_warn()  { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
  log_error() { echo -e "\033[0;31m[ERROR]\033[0m $*" >&2; }
  die()       { log_error "$*"; exit 1; }
  require_root() { [[ $EUID -eq 0 ]] || die "This script must be run as root."; }
fi

require_root

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

gb_to_pages() {
  local gb="$1"
  # 1 page = 4 KiB. Formula: (gb * 1024 * 1024 * 1024) / 4096
  echo $(( gb * 1024 * 1024 * 1024 / 4096 ))
}

detect_bootloader() {
  # Prefer proxmox-boot-tool status when available
  if command -v proxmox-boot-tool >/dev/null 2>&1; then
    local status
    status="$(proxmox-boot-tool status 2>/dev/null || true)"
    if echo "$status" | grep -qi "systemd-boot"; then
      echo "systemd-boot"
      return
    fi
    if echo "$status" | grep -qi "grub"; then
      echo "grub"
      return
    fi
  fi

  # Fallback: inspect EFI boot entries
  if command -v efibootmgr >/dev/null 2>&1; then
    local efi
    efi="$(efibootmgr -v 2>/dev/null || true)"
    if echo "$efi" | grep -qi "systemd-boot"; then
      echo "systemd-boot"
      return
    fi
    if echo "$efi" | grep -qi "grub"; then
      echo "grub"
      return
    fi
  fi

  # Last resort: presence of config files
  if [[ -f /etc/kernel/cmdline ]]; then
    echo "systemd-boot"
  elif [[ -f /etc/default/grub ]]; then
    echo "grub"
  else
    echo "unknown"
  fi
}

current_ttm_from_cmdline() {
  local cmdline
  cmdline="$(cat /proc/cmdline 2>/dev/null || true)"
  if [[ "$cmdline" =~ ttm\.pages_limit=([0-9]+) ]]; then
    echo "${BASH_REMATCH[1]}"
  else
    echo ""
  fi
}

apply_systemd_boot() {
  local pages="$1"
  local cmdline_file="/etc/kernel/cmdline"
  local backup="${cmdline_file}.bak.$(date +%Y%m%d-%H%M%S)"

  if [[ ! -f "$cmdline_file" ]]; then
    die "Expected ${cmdline_file} for systemd-boot but it does not exist."
  fi

  cp -a "$cmdline_file" "$backup"
  log "Backed up ${cmdline_file} → ${backup}"

  # Remove any existing ttm.pages_limit and append the new one
  local content
  content="$(grep -v 'ttm\.pages_limit=' "$cmdline_file" | tr -s ' ' | sed 's/[[:space:]]*$//')"
  content="${content} ttm.pages_limit=${pages}"

  echo "$content" > "$cmdline_file"
  log_ok "Updated ${cmdline_file} with ttm.pages_limit=${pages}"

  if ! proxmox-boot-tool refresh; then
    log_error "proxmox-boot-tool refresh failed. Restoring backup."
    cp -a "$backup" "$cmdline_file"
    die "Failed to apply systemd-boot changes. Backup restored."
  fi
  log_ok "proxmox-boot-tool refresh completed."
}

apply_grub() {
  local pages="$1"
  local grub_file="/etc/default/grub"
  local backup="${grub_file}.bak.$(date +%Y%m%d-%H%M%S)"

  if [[ ! -f "$grub_file" ]]; then
    die "Expected ${grub_file} for GRUB but it does not exist."
  fi

  cp -a "$grub_file" "$backup"
  log "Backed up ${grub_file} → ${backup}"

  # Ensure GRUB_CMDLINE_LINUX_DEFAULT exists and update/insert ttm.pages_limit
  if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub_file"; then
    # Strip existing ttm.pages_limit from the quoted value, then re-add
    sed -i -E "s/(GRUB_CMDLINE_LINUX_DEFAULT=\")([^\"]*)\"/\1\2 ttm.pages_limit=${pages}\"/" "$grub_file"
    # Clean any duplicate that might have been introduced
    sed -i -E "s/ttm\.pages_limit=[0-9]+/ttm.pages_limit=${pages}/g" "$grub_file"
  else
    echo "GRUB_CMDLINE_LINUX_DEFAULT=\"quiet ttm.pages_limit=${pages}\"" >> "$grub_file"
  fi

  log_ok "Updated ${grub_file}"

  if ! update-grub; then
    log_error "update-grub failed. Restoring backup."
    cp -a "$backup" "$grub_file"
    die "Failed to regenerate GRUB config. Backup restored."
  fi
  log_ok "update-grub completed."

  # Also refresh proxmox-boot-tool if present (some hybrid setups need both)
  if command -v proxmox-boot-tool >/dev/null 2>&1; then
    proxmox-boot-tool refresh || log_warn "proxmox-boot-tool refresh returned non-zero (continuing)"
  fi
}

verify_current() {
  local expected_pages="${1:-}"
  local current
  current="$(current_ttm_from_cmdline)"

  if [[ -z "$current" ]]; then
    log_warn "ttm.pages_limit is not present in /proc/cmdline"
    return 1
  fi

  log "Current ttm.pages_limit in /proc/cmdline: ${current} pages (~$(( current * 4096 / 1024 / 1024 / 1024 )) GB)"

  if [[ -n "$expected_pages" && "$current" != "$expected_pages" ]]; then
    log_warn "Expected ${expected_pages} but got ${current}. A reboot may be required."
    return 1
  fi

  # Also show GTT total if available
  if [[ -e /sys/class/drm/card0/device/mem_info_gtt_total ]]; then
    local gtt_bytes
    gtt_bytes="$(cat /sys/class/drm/card0/device/mem_info_gtt_total 2>/dev/null || echo 0)"
    if [[ "$gtt_bytes" =~ ^[0-9]+$ && "$gtt_bytes" -gt 0 ]]; then
      log_ok "GTT total reported by amdgpu: $(( gtt_bytes / 1024 / 1024 / 1024 )) GB"
    fi
  fi

  log_ok "Verification complete."
  return 0
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

DRY_RUN=false
VERIFY_ONLY=false
TARGET_GB=100

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --verify)  VERIFY_ONLY=true; shift ;;
    -h|--help)
      cat <<EOF
Usage: $0 [OPTIONS] [TARGET_GB]

Options:
  --dry-run     Show what would be changed without applying
  --verify      Only check the current running cmdline (no changes)
  -h, --help    Show this help

TARGET_GB     Desired shared memory in GB (default: 100)
              Examples: 96, 100, 108

Recommended for 128 GB EVO-X2: 96–108 GB.
EOF
      exit 0
      ;;
    *)
      if [[ "$1" =~ ^[0-9]+$ ]]; then
        TARGET_GB="$1"
      else
        die "Unknown argument: $1"
      fi
      shift
      ;;
  esac
done

if [[ "$VERIFY_ONLY" == true ]]; then
  verify_current
  exit $?
fi

# Sanity checks
if [[ "$TARGET_GB" -lt 16 || "$TARGET_GB" -gt 120 ]]; then
  die "TARGET_GB must be between 16 and 120 (got ${TARGET_GB})"
fi

PAGES="$(gb_to_pages "$TARGET_GB")"
BOOTLOADER="$(detect_bootloader)"

log "Target: ${TARGET_GB} GB → ${PAGES} pages"
log "Detected bootloader: ${BOOTLOADER}"

if [[ "$DRY_RUN" == true ]]; then
  log "[DRY-RUN] Would set ttm.pages_limit=${PAGES} using ${BOOTLOADER} method."
  log "[DRY-RUN] No changes made."
  exit 0
fi

case "$BOOTLOADER" in
  systemd-boot)
    apply_systemd_boot "$PAGES"
    ;;
  grub)
    apply_grub "$PAGES"
    ;;
  *)
    die "Could not determine bootloader. Please set ttm.pages_limit=${PAGES} manually.
See docs/setup.md for instructions."
    ;;
esac

log ""
log_ok "Kernel command line updated."
log "A reboot is required for the change to take effect."
log "After reboot, verify with:"
log "  $0 --verify"
log "  cat /proc/cmdline | grep ttm"
log "  cat /sys/class/drm/card0/device/mem_info_gtt_total"
