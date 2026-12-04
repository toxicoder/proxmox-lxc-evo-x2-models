#!/usr/bin/env bash
# Pull the pre-built LXC template from GHCR and place it in Proxmox template storage
# Usage: curl -fsSL .../scripts/pull-template.sh | bash -s -- [tag] [storage]
set -euo pipefail

TAG="${1:-latest}"
STORAGE="${2:-local}"
REPO="ghcr.io/toxicoder/proxmox-lxc-evo-x2-models"
TEMPLATE_NAME="proxmox-lxc-evo-x2-models.tar.zst"
DEST="/var/lib/vz/template/cache"

if ! command -v oras >/dev/null 2>&1; then
  echo "[INFO] Installing oras..."
  curl -fsSL -o /tmp/oras.tar.gz https://github.com/oras-project/oras/releases/download/v1.2.0/oras_1.2.0_linux_amd64.tar.gz
  tar -xzf /tmp/oras.tar.gz -C /usr/local/bin oras
  chmod +x /usr/local/bin/oras
  rm -f /tmp/oras.tar.gz
fi

echo "[INFO] Pulling ${REPO}:${TAG}..."
oras pull "${REPO}:${TAG}" -o .

if [[ ! -f "${TEMPLATE_NAME}" ]]; then
  echo "[ERROR] Expected template file not found after pull" >&2
  exit 1
fi

echo "[INFO] Moving template to Proxmox cache..."
mkdir -p "${DEST}"
mv "${TEMPLATE_NAME}" "${DEST}/"
chown root:root "${DEST}/${TEMPLATE_NAME}"

echo "[OK] Template available at ${DEST}/${TEMPLATE_NAME}"
echo "Create a container with:"
echo "  pct create <CTID> local:vztmpl/${TEMPLATE_NAME} ..."
