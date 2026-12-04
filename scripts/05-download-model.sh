#!/usr/bin/env bash
# Download a specific GGUF model into /models (flat, no subdirs).
# Skips if matching files already exist.
# Usage: ./05-download-model.sh qwen3.6-35b-a3b
#        ./05-download-model.sh inkling-2-mini
#        ./05-download-model.sh flint-v1.1
#        ./05-download-model.sh qwen4-35b-a3b
set -euo pipefail

log()       { echo -e "\033[0;34m[INFO]\033[0m $*"; }
log_ok()    { echo -e "\033[0;32m[OK]\033[0m $*"; }
log_warn()  { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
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

# Skip if files already present
EXISTING=$(find "${DEST}" -maxdepth 1 -name "*${QUANT}*.gguf" -type f 2>/dev/null | wc -l)
if [[ "${EXISTING}" -ge 1 ]]; then
  log_ok "Model already present in ${DEST} (${EXISTING} file(s)). Skipping download."
  ls -lh "${DEST}"/*${QUANT}*.gguf
  exit 0
fi

log "Downloading ${REPO} (${QUANT}) into ${DEST} (flat)..."

# Prefer huggingface-cli; fall back to python that downloads all matching shards flat
if command -v huggingface-cli >/dev/null 2>&1; then
  huggingface-cli download "${REPO}" --include "*${QUANT}*.gguf" --local-dir "${DEST}" --local-dir-use-symlinks False
  # Flatten any nested files
  find "${DEST}" -name "*${QUANT}*.gguf" -type f -exec mv -f {} "${DEST}/" \;
else
  pip3 install --break-system-packages -q huggingface_hub
  python3 - <<PY
from huggingface_hub import hf_hub_download, list_repo_files
import os, shutil
repo = "${REPO}"
quant = "${QUANT}"
dest = "${DEST}"
files = list_repo_files(repo)
targets = [f for f in files if quant in f and f.endswith(".gguf")]
if not targets:
    raise SystemExit(f"No GGUF matching {quant} found in {repo}")
print(f"Found {len(targets)} file(s) for {quant}")
for f in sorted(targets):
    print(f"Downloading {f}...")
    path = hf_hub_download(repo_id=repo, filename=f, local_dir=dest, local_dir_use_symlinks=False)
    # Move to flat dest if nested
    base = os.path.basename(path)
    final = os.path.join(dest, base)
    if path != final:
        shutil.move(path, final)
        # Clean empty parent dirs
        parent = os.path.dirname(path)
        while parent != dest and not os.listdir(parent):
            os.rmdir(parent)
            parent = os.path.dirname(parent)
print("Done.")
PY
fi

log_ok "Model downloaded. Files in ${DEST}:"
ls -lh "${DEST}"/*${QUANT}*.gguf 2>/dev/null || log_warn "No matching .gguf files found."
