#!/usr/bin/env bash
# Launch llama-server with optimized flags for Strix Halo / 128 GB.
# Used by systemd or can be run manually.
set -euo pipefail

# Ensure shared libraries are found (installed to /usr/local/lib)
export LD_LIBRARY_PATH="/usr/local/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

MODEL_FILE="${MODEL_FILE:-$(ls /models/*.gguf 2>/dev/null | head -1)}"
CONTEXT="${CONTEXT:-131072}"

if [[ -z "${MODEL_FILE}" || ! -f "${MODEL_FILE}" ]]; then
  echo "[ERROR] No model file found. Set MODEL_FILE or place a .gguf in /models." >&2
  exit 1
fi

echo "[INFO] Starting llama-server with ${MODEL_FILE}"
echo "[INFO] Context: ${CONTEXT} | Flash Attention: on | ngl: 99"

exec llama-server \
  -m "${MODEL_FILE}" \
  -fa on \
  -c "${CONTEXT}" \
  --temp 1.0 \
  --top-p 0.95 \
  --top-k 20 \
  -ngl 99 \
  --host 0.0.0.0 \
  --port 8080
