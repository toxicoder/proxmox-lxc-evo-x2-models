#!/usr/bin/env bash
# Build and install llama.cpp with HIP/ROCm for gfx1151 (Strix Halo).
# Run INSIDE the LXC. Idempotent (skips rebuild if binary exists unless FORCE=1).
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

FORCE="${FORCE:-0}"
LLAMA_BIN="/usr/local/bin/llama-server"

if [[ -x "${LLAMA_BIN}" && "${FORCE}" != "1" ]]; then
  log_ok "llama-server already installed at ${LLAMA_BIN}. Set FORCE=1 to rebuild."
  exit 0
fi

log "Installing ROCm userspace (for HIP build)..."
# Ensure keyrings dir exists
mkdir -p /etc/apt/keyrings

# AMD ROCm apt repo for noble
if ! command -v gpg >/dev/null 2>&1; then
  apt-get update
  apt-get install -y --no-install-recommends gnupg
fi

curl -fsSL https://repo.radeon.com/rocm/rocm.gpg.key | gpg --dearmor -o /etc/apt/keyrings/rocm.gpg
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] https://repo.radeon.com/rocm/apt/latest noble main" > /etc/apt/sources.list.d/rocm.list
apt-get update
apt-get install -y --no-install-recommends rocm-hip-sdk rocm-smi rocminfo || log_warn "ROCm install had issues (continuing if possible)"

export ROCM_PATH=/opt/rocm
export PATH="${ROCM_PATH}/bin:${PATH}"
export HSA_OVERRIDE_GFX_VERSION=11.5.1

log "Cloning and building llama.cpp (HIP, gfx1151)..."
WORKDIR="/opt/llama.cpp-build"
rm -rf "${WORKDIR}"
git clone --depth 1 https://github.com/ggml-org/llama.cpp.git "${WORKDIR}"
cd "${WORKDIR}"

cmake -B build -G Ninja \
  -DGGML_HIP=ON \
  -DGPU_TARGETS=gfx1151 \
  -DGGML_HIP_ROCWMMA_FATTN=ON \
  -DGGML_HIP_NO_VMM=ON \
  -DCMAKE_BUILD_TYPE=Release \
  -DLLAMA_CURL=ON

cmake --build build --config Release -j"$(nproc)" --target llama-server

install -m 755 build/bin/llama-server "${LLAMA_BIN}"

# Cleanup
rm -rf "${WORKDIR}"

log_ok "llama-server installed to ${LLAMA_BIN}"
log "Verify with: llama-server --help | head"
