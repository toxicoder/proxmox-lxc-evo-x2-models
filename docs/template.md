# LXC Template

A pre-built LXC template can be published as an OCI artifact to GHCR (similar to the RTX 5090 project).

Pull it with:

```bash
curl -fsSL https://raw.githubusercontent.com/toxicoder/proxmox-lxc-evo-x2-models/main/scripts/pull-template.sh | bash -s -- latest
```

Then create a container from the template and continue with the container scripts.
