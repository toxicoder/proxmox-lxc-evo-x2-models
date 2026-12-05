# Proxmox LXC for Serving Optimized Models on GMKtec EVO-X2 (Strix Halo)

Reproducible, idempotent setup for running an LXC container on Proxmox VE that serves high-quality GGUF models on the GMKtec EVO-X2 (AMD Ryzen AI Max+ 395 / Radeon 8060S / gfx1151, 128 GB unified memory).

**Only one model runs at a time** — this maximizes the ~256 GB/s bandwidth. Multiple models can be kept on disk simultaneously for easy switching.

**Tested style against:** Proxmox VE with modern kernels that support Strix Halo natively.

## Quick Start

For the complete recommended setup (BIOS UMA + TTM/GTT + LXC), see **[docs/setup.md](docs/setup.md)**.

The most important host-side step is raising the dynamic GPU memory limit:

```bash
sudo ./scripts/00-set-ttm-limit.sh 100   # ~100 GB shared via GTT
# then reboot and verify
sudo ./scripts/00-set-ttm-limit.sh --verify
```

## Models (Unsloth Dynamic quants)

| Model | HF Repo | Recommended Quant | Approx Size | Practical Context | Max Concurrent (128k) |
|-------|---------|-------------------|-------------|-------------------|-----------------------|
| **Qwen3.6-35B-A3B** | `unsloth/Qwen3.6-35B-A3B-GGUF` | `UD-Q4_K_XL` | ~22.4 GB | 128k comfortable | 4–6 |
| **Inkling-2-Mini** | `unsloth/Inkling-2-Mini-GGUF` | `UD-Q4_K_XL` | 17.63 GB | 128k comfortable | 6–8 |
| **Flint v1.1** | `unsloth/flint-v1.1-GGUF` | `UD-Q4_K_XL` | ~25.1 GB | 128k comfortable | 4–6 |
| **Qwen4-35B-A3B** | `unsloth/Qwen4-35B-A3B-GGUF` | `UD-Q4_K_XL` | ~36.2 GB | 64k–128k | 2–4 |

### Context & Concurrency Notes (EVO-X2, 128 GB unified)

- Default in the launch script is **131072** (128k). All four models fit this on 128 GB with the recommended Q4 quants.
- Qwen4-35B-A3B is the largest; at full 128k you may want to drop to 64k–96k under heavy concurrent load to keep headroom.
- Concurrency figures assume `-fa on`, reasonable prompt lengths, and one model loaded. Higher concurrency is possible with shorter contexts.
- To change context at runtime, edit `/opt/launch-llama.sh` or set the `CONTEXT` environment variable in the systemd unit, then `systemctl restart llama-server`.

## Shared Models Storage

Models live in a **Proxmox-managed shared directory** that can be mounted into any number of containers at the same time. They survive container recreation, deletion, or reinstalls.

| Location | Path |
|----------|------|
| **Host (persistent, shared)** | `/var/lib/vz/evo-x2-models` |
| **Inside container** | `/models` (Proxmox mount point) |

The bootstrap / `02-create-lxc.sh` creates the directory and configures the mount point automatically. You can attach the same directory to additional containers with:

```bash
pct set <CTID> --mp0 /var/lib/vz/evo-x2-models,mp=/models
```

You can download any combination of the four models into `/models`; only the one referenced by the systemd unit runs.

## Key Paths & Endpoints

| Item | Value |
|------|-------|
| **API Port** | **8080** (OpenAI-compatible) |
| **Default Context Length** | **131,072 tokens (128k)** |
| API Base URL | `http://<container-ip>:8080` |
| Chat endpoint | `http://<container-ip>:8080/v1/chat/completions` |
| Models directory (container) | `/models` |
| Models directory (host, shared) | `/var/lib/vz/evo-x2-models` |
| Launch script | `/opt/launch-llama.sh` |
| Systemd service | `llama-server` |
| Default CTID | `300` |

## Features

- Idempotent scripts (safe to re-run)
- Clear colored logging
- Robust error handling and early exits
- Device passthrough via modern `pct set --devN` for `/dev/kfd` + `/dev/dri`
- Zero-dependency host bootstrap via `curl`
- All scripts are fully pipe-safe under `set -u`
- Container scripts refuse to run on the Proxmox host
- End-to-end: host prep → LXC → llama.cpp (HIP/gfx1151) → model download → serving
- **Auto-starts the model server on container boot** (systemd)
- Shell access remains fully available via `pct enter`
- Default context length: **128k**
- Four model variants for easy switching
- **Shared models directory** (Proxmox mount point) usable by multiple containers

## 1. Host Bootstrap

```bash
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/bootstrap.sh?$(date +%s)" | bash
```

## 2. Inside the Container

```bash
pct start 300
pct enter 300

curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/03-container-setup.sh?$(date +%s)" | bash
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/04-install-llamacpp.sh?$(date +%s)" | bash

# Download one or more models (they coexist on disk)
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/05-download-model.sh?$(date +%s)" | bash -s -- qwen3.6-35b-a3b
# or: inkling-2-mini
# or: flint-v1.1
# or: qwen4-35b-a3b

curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/launch-llama.sh?$(date +%s)" -o /opt/launch-llama.sh
chmod +x /opt/launch-llama.sh
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/06-enable-autostart.sh?$(date +%s)" | bash
```

## Choosing Which Model Runs

Multiple GGUFs can live side-by-side in `/models`. The running model is controlled by the `MODEL_FILE` environment variable in the systemd unit.

### List available models
```bash
ls -lh /models/*.gguf
```

### Switch the running model (recommended)
```bash
# Stop the service
systemctl stop llama-server

# Point at the model you want (example: Qwen4)
systemctl set-environment MODEL_FILE=/models/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf

# Or edit the unit directly
systemctl edit llama-server
# add under [Service]:
# Environment="MODEL_FILE=/models/YourChosenModel-00001-of-00002.gguf"

systemctl daemon-reload
systemctl start llama-server
```

### One-shot manual launch (no systemd)
```bash
export HSA_OVERRIDE_GFX_VERSION=11.5.1
export MODEL_FILE=/models/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf
/opt/launch-llama.sh
```

If `MODEL_FILE` is unset, the launch script falls back to the first `.gguf` it finds in `/models`.

## Service Management (inside container)

```bash
systemctl status llama-server
journalctl -u llama-server -f
systemctl restart llama-server
```

## Quick API Test

```bash
curl http://<container-ip>:8080/v1/models
```

## Notes for EVO-X2 / Strix Halo

- Prefer recent kernels so `amdgpu` supports gfx1151 natively.
- Set BIOS VGM / GTT high enough (96 GB+ recommended) so the iGPU can address most of the 128 GB.
- ROCm/HIP path is the primary recommendation; Vulkan is available as a fallback in the build.
- With 128 GB you can comfortably run the recommended Q4/Q5 quants + long context (including the larger Qwen4-35B-A3B).
- Monitor with `rocminfo` (after `export HSA_OVERRIDE_GFX_VERSION=11.5.1`) and `htop` / `free -h` while testing concurrency.
- Models live in the shared host directory `/var/lib/vz/evo-x2-models` and are mounted into containers via a Proxmox mount point. Recreating an LXC does not require re-downloading, and the same directory can be shared across multiple containers.

## License

MIT
