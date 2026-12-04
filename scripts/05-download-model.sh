#!/usr/bin/env bash
# Download a specific GGUF model into /models.
# Usage: ./05-download-model.sh qwen3.6-35b-a3b
#        ./05-download-model.sh inkling-2-mini
#        ./05-download-model.sh flint-v1.1
#        ./05-download-model.sh qwen4-35b-a3b
set -euo pipefail

log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
log_error() { echo -e "\033[0;31m[ERROR]\033[0m $*" >&2; }
die()       { log_error "$*"; exit 1; }

if [[ $EUID -ne 0 ]]; then
  die "Run as root inside the container."
fi

MODEL="${1:?Usage: $0 <model>   (qwen3.6-35b-a3b | inkling-2-mini | flint-v1.1 | qwen4-35b-a3b)}"
DEST="/models"

mkdir -p "${DEST}"

case "${MODEL}" in
  qwen3.6-35b-a3b)
    REPO="unsloth/Qwen3.6-35B-A3B-GGUF"
    QUANT="UD-Q4_K_XL"
    ;;
  inkling-2-mini)
    REPO="unsloth/Inkling-2-Mini-GGUF"
    QUANT="UD-Q4_K_XL"
    ;;
  flint-v1.1)
    REPO="unsloth/flint-v1.1-GGUF"
    QUANT="UD-Q4_K_XL"
    ;;
  qwen4-35b-a3b)
    REPO="unsloth/Qwen4-35B-A3B-GGUF"
    QUANT="UD-Q4_K_XL"
    ;;
  *)
    die "Unknown model: ${MODEL}. Choose: qwen3.6-35b-a3b | inkling-2-mini | flint-v1.1 | qwen4-35b-a3b"
    ;;
esac

log "Downloading ${REPO} (${QUANT}) into ${DEST}..."

# Use huggingface-cli if available, otherwise python
if command -v huggingface-cli >/dev/null 2>&1; then
  huggingface-cli download "${REPO}" --include "*${QUANT}*.gguf" --local-dir "${DEST}" --local-dir-use-symlinks False
else
  pip3 install --break-system-packages huggingface_hub >/dev/null
  python3 - <<PY
from huggingface_hub import hf_hub_download, list_repo_files
import os
repo = "${REPO}"
quant = "${QUANT}"
files = list_repo_files(repo)
target = [f for f in files if quant in f and f.endswith(".gguf")]
if not target:
    raise SystemExit(f"No GGUF matching {quant} found in {repo}")
print(f"Downloading {target[0]}...")
hf_hub_download(repo_id=repo, filename=target[0], local_dir="${DEST}", local_dir_use_symlinks=False)
print("Done.")
PY
fi

log_ok "Model downloaded. Files in ${DEST}:"
ls -lh "${DEST}"/*.gguf 2>/dev/null || log_warn "No .gguf files found yet."
