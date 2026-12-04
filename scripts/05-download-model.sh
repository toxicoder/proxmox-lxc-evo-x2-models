#!/usr/bin/env bash
# Download a specific GGUF model into /models (flat, no subdirs).
# Migrates any existing copies from previous locations, then skips download if present.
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

mkdir -p "${DEST}" || die "Cannot create ${DEST} (permissions?)"

# Keep Hugging Face cache off the (possibly restricted) models mount
export HF_HOME="/root/.cache/huggingface"
mkdir -p "${HF_HOME}"

case "${MODEL}" in
  qwen3.6-35b-a3b)
    REPO="unsloth/Qwen3.6-35B-A3B-GGUF"
    QUANT="UD-Q4_K_XL"
    NAME_PATTERN="Qwen3.6-35B-A3B"
    ;;
  inkling-2-mini)
    REPO="unsloth/Inkling-2-Mini-GGUF"
    QUANT="UD-Q4_K_XL"
    NAME_PATTERN="Inkling-2-Mini"
    ;;
  flint-v1.1)
    REPO="unsloth/flint-v1.1-GGUF"
    QUANT="UD-Q4_K_XL"
    NAME_PATTERN="flint-v1.1"
    ;;
  qwen4-35b-a3b)
    REPO="unsloth/Qwen4-35B-A3B-GGUF"
    QUANT="UD-Q4_K_XL"
    NAME_PATTERN="Qwen4-35B-A3B"
    ;;
  *)
    die "Unknown model: ${MODEL}. Choose: qwen3.6-35b-a3b | inkling-2-mini | flint-v1.1 | qwen4-35b-a3b"
    ;;
esac

# ---------------------------------------------------------------------------
# Migrate existing GGUFs for this model from previous locations into DEST
# ---------------------------------------------------------------------------
log "Checking for existing ${NAME_PATTERN} GGUFs to migrate..."

OLD_SEARCH_PATHS=(
  "/root"
  "/opt"
  "/tmp"
  "/home"
  "/var/tmp"
)

migrated=0
while IFS= read -r -d '' f; do
  if [[ "${f}" == "${DEST}"/* ]]; then
    continue
  fi
  base=$(basename "${f}")
  dest_path="${DEST}/${base}"
  if [[ ! -f "${dest_path}" ]]; then
    log "Migrating ${f} -> ${dest_path}"
    mv "${f}" "${dest_path}" || log_warn "Could not move ${f}"
    migrated=$((migrated + 1))
  else
    log_warn "Duplicate found, removing old copy: ${f}"
    rm -f "${f}" || true
  fi
done < <(find "${OLD_SEARCH_PATHS[@]}" / -maxdepth 5 -name "*${NAME_PATTERN}*${QUANT}*.gguf" -type f \
  ! -path "${DEST}/*" \
  ! -path "/proc/*" ! -path "/sys/*" ! -path "/dev/*" \
  -print0 2>/dev/null || true)

if [[ ${migrated} -gt 0 ]]; then
  log_ok "Migrated ${migrated} file(s) into ${DEST}"
fi

# ---------------------------------------------------------------------------
# Skip download only if this specific model is already present in DEST
# ---------------------------------------------------------------------------
EXISTING=$(find "${DEST}" -maxdepth 1 -name "*${NAME_PATTERN}*${QUANT}*.gguf" -type f 2>/dev/null | wc -l)
if [[ "${EXISTING}" -ge 1 ]]; then
  log_ok "${MODEL} already present in ${DEST} (${EXISTING} file(s)). Skipping download."
  ls -lh "${DEST}"/*${NAME_PATTERN}*${QUANT}*.gguf
  exit 0
fi

# ---------------------------------------------------------------------------
# Download
# ---------------------------------------------------------------------------
log "Downloading ${REPO} (${QUANT}) into ${DEST} (flat)..."

if command -v huggingface-cli >/dev/null 2>&1; then
  huggingface-cli download "${REPO}" --include "*${QUANT}*.gguf" --local-dir "${DEST}" --local-dir-use-symlinks False
  find "${DEST}" -name "*${NAME_PATTERN}*${QUANT}*.gguf" -type f -exec mv -f {} "${DEST}/" \;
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
    base = os.path.basename(path)
    final = os.path.join(dest, base)
    if path != final:
        shutil.move(path, final)
        parent = os.path.dirname(path)
        while parent != dest and os.path.isdir(parent) and not os.listdir(parent):
            os.rmdir(parent)
            parent = os.path.dirname(parent)
print("Done.")
PY
fi

log_ok "Model downloaded. Files in ${DEST}:"
ls -lh "${DEST}"/*${NAME_PATTERN}*${QUANT}*.gguf 2>/dev/null || log_warn "No matching .gguf files found."
