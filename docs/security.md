# Security and Device Health

← [README](../README.md)

## Security

| Area | Setting | Where it's set |
|---|---|---|
| SSH | Keys only (imported from GitHub), password auth off | [Phase 1.5](01-os-and-bios.md#15-basic-hardening-all-nodes) |
| Exposure | No router port forwards; remote only via Tailscale | [Phase 3.5](03-networking.md#35-tailscale-on-all-three-nodes) |
| Updates | `unattended-upgrades` for security patches | Phase 1.5 |
| Secrets | k3s token, kubeconfig, desktop password kept out of Git | `.gitignore` |
| Lab | Default-deny NetworkPolicy; targets ClusterIP only | [Phase 5.4](05-workloads.md#54-pentest-lab) |

## Device health

Running all three 24/7 draws ~35 W (≈ $3–4/month).

| Area | Setting |
|---|---|
| Laptop batteries | BIOS → Battery Charge Configuration → Primarily AC Use |
| Laptop lids | logind `HandleLidSwitch=ignore`, `HandleLidSwitchExternalPower=ignore` |
| Power loss | OptiPlex AC Recovery → Power On; laptops Wake on AC |
| Dust / heat | Rack is beside the furnace: blow out fans every few months; nothing stacked on closed laptops |
| Disks | SSD only (etcd writes constantly) |

## Maintenance log

| Date | What | Notes |
|---|---|---|
| | | |
