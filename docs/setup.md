# Full Setup Guide: EVO-X2 + Proxmox LXC for High tok/s Inference

This guide walks through the complete recommended configuration for running inference containers on a GMKtec EVO-X2 (Ryzen AI Max+ 395 / 128 GB) under Proxmox VE.

The goal is:

- Small fixed UMA Frame Buffer in the BIOS
- Large dynamic GTT/TTM allocation on the Proxmox host
- One (or more) unprivileged LXC containers with `/dev/kfd` + `/dev/dri` passed through

## Prerequisites

- GMKtec EVO-X2 with 128 GB RAM
- Proxmox VE installed (UEFI recommended)
- BIOS version 1.04 or newer
- Physical keyboard + monitor (or IPMI/iKVM) for the BIOS step
- Root access on the Proxmox host

## Step 1: BIOS – Set a Small UMA Frame Buffer

1. Fully power off the EVO-X2.
2. Power it on and repeatedly press **ESC** until the Aptio Setup BIOS appears.
3. Go to the **Advanced** tab.
4. Select **GFX Configuration** → Enter.
5. Set **iGPU Configuration** to **UMA_SPECIFIED**.
6. Set **UMA Frame Buffer Size** to the smallest practical value:
   - Preferred: **512 MB**
   - Acceptable: **2 GB** (or the lowest option your BIOS offers)
7. Save & Exit.

The machine will reboot. Let Proxmox come back up before continuing.

> Why small? The fixed UMA reservation is permanently locked away from the OS. We only need a tiny amount for the display framebuffer. The bulk of the GPU memory will come from the dynamic TTM/GTT pool configured next.

## Step 2: Configure ttm.pages_limit on the Proxmox Host

The repository includes a helper script that detects whether your Proxmox host is using systemd-boot or GRUB and applies the change safely.

### Quick start (recommended)

From the Proxmox host (as root):

```bash
# Clone or update the repo
git clone https://github.com/toxicoder/proxmox-lxc-evo-x2-models.git
cd proxmox-lxc-evo-x2-models

# Set ~100 GB shared memory (recommended for 128 GB systems)
sudo ./scripts/00-set-ttm-limit.sh 100

# Or try a dry-run first
sudo ./scripts/00-set-ttm-limit.sh --dry-run 100
```

The script will:

- Detect the bootloader
- Back up the relevant config file
- Add or update `ttm.pages_limit`
- Run `proxmox-boot-tool refresh` or `update-grub` as appropriate
- Tell you to reboot

### Recommended values

| Desired shared memory | Argument to script | Notes |
|-----------------------|--------------------|-------|
| 96 GB                 | `96`               | Conservative |
| **100 GB**            | **`100`**          | **Good default** |
| 108 GB                | `108`              | Aggressive (leave less for the host) |

### Verify after reboot

```bash
sudo ./scripts/00-set-ttm-limit.sh --verify
# or manually:
cat /proc/cmdline | grep ttm
cat /sys/class/drm/card0/device/mem_info_gtt_total
```

You should see a large GTT value (close to the GB target you chose).

## Step 3: Host Preparation

```bash
sudo ./scripts/01-host-prep.sh
```

This confirms the `amdgpu` module is loaded and that `/dev/dri/renderD128` and `/dev/kfd` exist.

## Step 4: Create the Inference LXC

```bash
# Example: create container 100
sudo ./scripts/02-create-lxc.sh 100
```

The script creates an unprivileged Ubuntu 24.04 LXC, sets a reasonable core count, mounts the shared models directory, and passes through the iGPU devices.

## Step 5: Finish Container Setup

Inside the container (or via the remaining scripts):

```bash
# From the host
sudo ./scripts/03-container-setup.sh 100
sudo ./scripts/04-install-llamacpp.sh 100
sudo ./scripts/05-download-model.sh 100 qwen3.6-35b-a3b   # or another model
sudo ./scripts/06-enable-autostart.sh 100
```

Or follow the individual script comments / README for manual steps.

## Step 6: Launch and Test

Once the model is downloaded and the service is enabled:

```bash
pct enter 100
systemctl status llama-server
# or check logs
journalctl -u llama-server -f
```

A successful start should show the model fully offloaded to the GPU and high tokens/sec on MoE models.

## Troubleshooting

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `ttm.pages_limit` missing after reboot | Bootloader config not refreshed | Re-run `00-set-ttm-limit.sh` and confirm `proxmox-boot-tool refresh` or `update-grub` succeeded |
| GTT total is still small | BIOS UMA is very large, or TTM not applied | Reduce BIOS UMA, re-apply TTM, reboot |
| Container cannot see GPU | Missing device passthrough | Confirm `02-create-lxc.sh` added `/dev/kfd` and `/dev/dri` |
| Low tok/s | Model partially on CPU, or wrong backend | Check llama.cpp logs for offload percentage; prefer Vulkan or a properly built HIP binary with `-ngl 999` |

## Optional: Manual Method

If you prefer not to use the script:

**systemd-boot** (common on ZFS + UEFI):

```bash
nano /etc/kernel/cmdline
# append: ttm.pages_limit=26214400
proxmox-boot-tool refresh
reboot
```

**GRUB**:

```bash
nano /etc/default/grub
# add ttm.pages_limit=26214400 inside GRUB_CMDLINE_LINUX_DEFAULT
update-grub
reboot
```

## Summary of Recommended Settings

- BIOS UMA Frame Buffer: **512 MB** (or lowest available)
- `ttm.pages_limit`: **100 GB** equivalent (`26214400` pages)
- LXC cores: **12–16** (logical CPUs)
- LXC memory: high (e.g. 100–110 GB) with no swap
- Device passthrough: `/dev/kfd` + `/dev/dri`

This combination gives the GPU dynamic access to a large memory pool while keeping the Proxmox host and other containers healthy.
