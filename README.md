# Proxmox LXC for Serving Optimized Models on GMKtec EVO-X2 (Strix Halo)

Reproducible, idempotent setup for running an LXC container on Proxmox VE that serves high-quality GGUF models on the GMKtec EVO-X2 (AMD Ryzen AI Max+ 395 / Radeon 8060S / gfx1151, 128 GB unified memory).

**Only one model is intended to run at a time** — this maximizes the ~256 GB/s bandwidth and gives clean testing flexibility.

**Tested style against:** Proxmox VE with modern kernels that support Strix Halo natively.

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

## Key Paths & Endpoints

| Item | Value |
|------|-------|
| **API Port** | **8080** (OpenAI-compatible) |
| **Default Context Length** | **131,072 tokens (128k)** |
| API Base URL | `http://<container-ip>:8080` |
| Chat endpoint | `http://<container-ip>:8080/v1/chat/completions` |
| Models directory | `/models` |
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
- Four registry images / model variants for easy switching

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

# Download one model (only one at a time)
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/05-download-model.sh?$(date +%s)" | bash -s -- qwen3.6-35b-a3b
# or: inkling-2-mini
# or: flint-v1.1
# or: qwen4-35b-a3b

curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/launch-llama.sh?$(date +%s)" -o /opt/launch-llama.sh
chmod +x /opt/launch-llama.sh
curl -fsSL "https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/06-enable-autostart.sh?$(date +%s)" | bash
```

## Service Management (inside container)

```bash
systemctl status llama-server
journalctl -u llama-server -f
systemctl restart llama-server
```

## Switching Models

Stop the service, remove the current GGUF (or move it), download a different one, and restart:

```bash
systemctl stop llama-server
rm /models/*.gguf
# re-run 05-download-model.sh with a different model name
systemctl start llama-server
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

## License

MIT
