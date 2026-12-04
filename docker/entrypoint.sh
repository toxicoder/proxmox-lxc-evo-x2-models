#!/usr/bin/env bash
set -euo pipefail

MODEL_DIR="${MODEL_PATH:-/models}"
mkdir -p "$MODEL_DIR"

# If no GGUF present, try to download using the baked-in MODEL_REPO / QUANT
if ! ls "$MODEL_DIR"/*.gguf &>/dev/null; then
  if [ -n "${MODEL_REPO:-}" ]; then
    echo "Downloading model from ${MODEL_REPO} (quant: ${QUANT:-UD-Q4_K_XL})..."
    python3 - <<'PY'
from huggingface_hub import hf_hub_download, list_repo_files
import os
repo = os.environ["MODEL_REPO"]
quant = os.environ.get("QUANT", "UD-Q4_K_XL")
files = list_repo_files(repo)
target = [f for f in files if quant in f and f.endswith(".gguf")]
if not target:
    raise SystemExit(f"No GGUF matching {quant} found in {repo}")
hf_hub_download(repo_id=repo, filename=target[0], local_dir="/models", local_dir_use_symlinks=False)
print(f"Downloaded {target[0]}")
PY
  else
    echo "ERROR: No GGUF found in $MODEL_DIR and no MODEL_REPO set."
    exit 1
  fi
fi

MODEL_FILE=$(ls "$MODEL_DIR"/*.gguf | head -1)
echo "Using model: $MODEL_FILE"

# Default optimized flags for Strix Halo / 128 GB
exec llama-server \
  -m "$MODEL_FILE" \
  -fa on \
  -c "${CONTEXT:-131072}" \
  --temp "${TEMP:-1.0}" \
  --top-p "${TOP_P:-0.95}" \
  --top-k "${TOP_K:-20}" \
  -ngl 99 \
  "$@"
