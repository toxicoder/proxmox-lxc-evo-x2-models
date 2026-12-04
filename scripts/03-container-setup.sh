#!/usr/bin/env bash
# Basic container setup inside the LXC (packages, groups).
# Run INSIDE the LXC. Idempotent.
set -euo pipefail

log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
log_warn()  { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
log_error() { echo -e "\033[0;31m[ERROR]\033[0m $*" >&2; }
die()       { log_error "$*"; exit 1; }

if [[ $EUID -ne 0 ]]; then
  die "Run as root inside the container."
fi

if [[ -f /etc/pve/version ]] || command -v pveversion >/dev/null 2>&1; then
  die "This script must be run INSIDE the LXC, not on the Proxmox host."
fi

log "Updating package lists and installing base packages..."
apt-get update
apt-get install -y --no-install-recommends \
  build-essential cmake ninja-build git wget curl ca-certificates \
  libcurl4-openssl-dev pkg-config python3 python3-pip python3-venv \
  sudo gnupg software-properties-common

# Ensure apt keyrings directory exists (needed for ROCm)
mkdir -p /etc/apt/keyrings
chmod 755 /etc/apt/keyrings

# Ensure render/video groups exist and root is in them
getent group render >/dev/null || groupadd render
getent group video >/dev/null || groupadd video
usermod -aG render,video root || true

# Create models directory
mkdir -p /models
chmod 755 /models

log_ok "Container base setup complete."
log "Next: install llama.cpp (scripts/04-install-llamacpp.sh)"
