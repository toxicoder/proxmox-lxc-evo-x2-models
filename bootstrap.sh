#!/usr/bin/env bash
# Zero-dependency bootstrap for Proxmox host (GMKtec EVO-X2 / Strix Halo).
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/bootstrap.sh | bash
# Or with arguments:
#   curl -fsSL .../bootstrap.sh | bash -s -- 300 local-lvm
set -euo pipefail

CACHEBUST="$(date +%s)-$RANDOM"
REPO_RAW="https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main"
CTID="${1:-300}"
STORAGE="${2:-local-lvm}"
WORKDIR="$(mktemp -d /tmp/pve-evo-bootstrap.XXXXXX)"

cleanup() {
  rm -rf "${WORKDIR}"
}
trap cleanup EXIT

echo "[INFO] Proxmox LXC + EVO-X2 (Strix Halo) bootstrap (cachebust=${CACHEBUST})"
echo "[INFO] CTID=${CTID} STORAGE=${STORAGE}"
echo "[INFO] Working directory: ${WORKDIR}"

if ! command -v curl >/dev/null 2>&1; then
  echo "[ERROR] curl is required." >&2
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] Must run as root." >&2
  exit 1
fi

fetch() {
  local path="$1"
  local dest="${WORKDIR}/${path}"
  mkdir -p "$(dirname "${dest}")"
  echo "[INFO] Fetching ${path}..."
  curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" \
    "${REPO_RAW}/${path}?cb=${CACHEBUST}" -o "${dest}"
  chmod +x "${dest}" 2>/dev/null || true
}

# Download everything needed
fetch scripts/lib/common.sh
fetch scripts/01-host-prep.sh
fetch scripts/02-create-lxc.sh

echo "[INFO] Step 1/2: Host preparation (amdgpu / GTT checks)..."
bash "${WORKDIR}/scripts/01-host-prep.sh"

echo "[INFO] Step 2/2: Creating LXC with iGPU device passthrough..."
bash "${WORKDIR}/scripts/02-create-lxc.sh" "${CTID}" "${STORAGE}"

echo
echo "[OK] Bootstrap complete."
echo "Next steps:"
echo "  pct enter ${CTID}"
echo "  curl -fsSL ${REPO_RAW}/scripts/03-container-setup.sh | bash"
echo "  curl -fsSL ${REPO_RAW}/scripts/04-install-llamacpp.sh | bash"
echo "  # Then download a model and enable autostart (see README)"
