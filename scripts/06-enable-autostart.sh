#!/usr/bin/env bash
# Install and enable a systemd service that starts llama-server on container boot.
# Run INSIDE the LXC. Idempotent.
# Expects a model already downloaded in /models.
set -euo pipefail

log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
log_error() { echo -e "\033[0;31m[ERROR]\033[0m $*" >&2; }
die()       { log_error "$*"; exit 1; }

if [[ $EUID -ne 0 ]]; then
  die "Run as root inside the container."
fi

if [[ -f /etc/pve/version ]] || command -v pveversion >/dev/null 2>&1; then
  die "This script must be run INSIDE the LXC, not on the Proxmox host."
fi

LAUNCH_SCRIPT="/opt/launch-llama.sh"
SERVICE_NAME="llama-server"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"

# Download launch script if missing or force update
log "Fetching latest launch script..."
curl -fsSL -H "Cache-Control: no-cache" \
  "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/launch-llama.sh?cb=$(date +%s)" \
  -o "${LAUNCH_SCRIPT}"
chmod +x "${LAUNCH_SCRIPT}"

# Find a GGUF
MODEL_FILE=$(ls /models/*.gguf 2>/dev/null | head -1 || true)
if [[ -z "${MODEL_FILE}" ]]; then
  die "No GGUF found in /models. Run 05-download-model.sh first."
fi

log "Installing systemd unit ${SERVICE_NAME}.service (model: ${MODEL_FILE})..."

cat > "${SERVICE_FILE}" << EOF
[Unit]
Description=llama.cpp Server (EVO-X2 / Strix Halo)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Environment="MODEL_FILE=${MODEL_FILE}"
Environment="HSA_OVERRIDE_GFX_VERSION=11.5.1"
Environment="LD_LIBRARY_PATH=/usr/local/lib"
ExecStart=${LAUNCH_SCRIPT}
Restart=on-failure
RestartSec=10
TimeoutStartSec=300
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "${SERVICE_NAME}.service"
systemctl restart "${SERVICE_NAME}.service" || true

log_ok "Service ${SERVICE_NAME} installed and enabled."
log "Status: systemctl status ${SERVICE_NAME}"
log "Logs:   journalctl -u ${SERVICE_NAME} -f"
log "API:    http://<container-ip>:8080/v1/models"
