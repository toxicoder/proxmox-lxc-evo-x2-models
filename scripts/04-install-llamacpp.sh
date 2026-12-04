#!/usr/bin/env bash
# Build and install llama.cpp with HIP/ROCm for gfx1151 (Strix Halo).
# Falls back to Vulkan if ROCm install fails.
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
mkdir -p /etc/apt/keyrings

if ! command -v gpg >/dev/null 2>&1; then
  apt-get update
  apt-get install -y --no-install-recommends gnupg
fi

# Remove Ubuntu packages that conflict with ROCm versions
apt-get remove -y rocminfo hipcc rocm-cmake || true
apt-get autoremove -y || true

curl -fsSL https://repo.radeon.com/rocm/rocm.gpg.key | gpg --dearmor -o /etc/apt/keyrings/rocm.gpg
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/rocm.gpg] https://repo.radeon.com/rocm/apt/latest noble main" > /etc/apt/sources.list.d/rocm.list

# Pin ROCm repo higher than Ubuntu
echo -e 'Package: *\nPin: release o=repo.radeon.com\nPin-Priority: 600' > /etc/apt/preferences.d/rocm-pin-600

apt-get update

ROCM_OK=0
if apt-get install -y --no-install-recommends rocm-hip-sdk rocm-smi rocminfo; then
  ROCM_OK=1
  log_ok "ROCm HIP SDK installed"
else
  log_warn "ROCm install failed (dependency conflicts). Falling back to Vulkan."
fi

export HSA_OVERRIDE_GFX_VERSION=11.5.1

if [[ "${ROCM_OK}" == "1" ]]; then
  export ROCM_PATH=/opt/rocm
  export PATH="${ROCM_PATH}/bin:${PATH}"
  BUILD_FLAGS=(
    -DGGML_HIP=ON
    -DGPU_TARGETS=gfx1151
    -DGGML_HIP_ROCWMMA_FATTN=ON
    -DGGML_HIP_NO_VMM=ON
  )
  log "Building llama.cpp with HIP/ROCm (gfx1151)..."
else
  # Ensure Vulkan packages
  apt-get install -y --no-install-recommends libvulkan-dev vulkan-tools mesa-vulkan-drivers || true
  BUILD_FLAGS=(
    -DGGML_VULKAN=ON
  )
  log "Building llama.cpp with Vulkan fallback..."
fi

WORKDIR="/opt/llama.cpp-build"
rm -rf "${WORKDIR}"
git clone --depth 1 https://github.com/ggml-org/llama.cpp.git "${WORKDIR}"
cd "${WORKDIR}"

cmake -B build -G Ninja \
  "${BUILD_FLAGS[@]}" \
  -DCMAKE_BUILD_TYPE=Release

cmake --build build --config Release -j"$(nproc)" --target llama-server

# Install binary
install -m 755 build/bin/llama-server "${LLAMA_BIN}"

# Install shared libraries (libllama-server-impl.so, libggml*.so, etc.)
mkdir -p /usr/local/lib
find build -name "*.so*" -type f -exec cp -a {} /usr/local/lib/ \;
ldconfig

# Cleanup
rm -rf "${WORKDIR}"

log_ok "llama-server + shared libraries installed"
if [[ "${ROCM_OK}" == "1" ]]; then
  log "Backend: HIP/ROCm (gfx1151)"
else
  log "Backend: Vulkan (fallback)"
fi
log "Verify with: llama-server --help | head"
