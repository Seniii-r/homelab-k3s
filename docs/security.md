# Security and Device Health

← [README](../README.md)

## Security

| Area | Setting | Where it's set |
|---|---|---|
| SSH | ed25519 key (passphrase, ssh-agent), password + keyboard-interactive auth off via `00-hardening.conf` | [Phase 1.6](01-os-and-bios.md#16-ssh-keys-and-hardening-all-nodes) |
| Exposure | No router port forwards; remote only via Tailscale. Node key expiry off, subnet routes need admin approval | [Phase 3.5](03-networking.md#35-tailscale-on-all-three-nodes) |
| Admin UIs | Longhorn UI has no login: port-forward only, never a MetalLB IP | [Phase 4.5](04-storage.md#45-longhorn-ui) |
| Updates | `unattended-upgrades` for security patches | Phase 1.6 |
| Secrets | k3s token, kubeconfig, desktop password kept out of Git | `.gitignore` |
| Lab | Default-deny NetworkPolicy; targets ClusterIP only; targets can't reach LAN or internet (tested) | [Phase 5.4](05-workloads.md#54-pentest-lab) |
| Devbox | Key-only SSH (key from a Secret); ServiceAccount can only scale/watch in `workspace` and `lab` | [Phase 5.2](05-workloads.md#52-devbox-always-on) |
| Kali pods | No ServiceAccount token; desktop has AppArmor unconfined (decision 015), no extra capabilities, off by default | [Phase 5.3](05-workloads.md#53-kali-desktop-on-demand) |

## Device health

Running all three 24/7 draws ~35 W (≈ $3–4/month).

| Area | Setting |
|---|---|
| Laptop batteries | BIOS → Battery Charge Configuration → Primarily AC Use |
| Laptop lids | logind `HandleLidSwitch=ignore`, `HandleLidSwitchExternalPower=ignore` |
| Power loss | OptiPlex AC Recovery → Power On; laptops Wake on AC |
| Dust / heat | Rack is beside the furnace: blow out fans every few months; nothing stacked on closed laptops |
| Disks | SSD only (etcd writes constantly) |

## After any k3s upgrade

- [ ] `kubectl get storageclass`: only `longhorn` is (default)
- [ ] CoreDNS replicas = 2
- [ ] `apt policy open-iscsi`: not 2.1.12

## Maintenance log

| Date | What | Notes |
|---|---|---|
| 2026-11-27 | SSH passwords off on all nodes | Key login verified first |
| 2026-12-15 | Tailscale remote access | No port forwards; node key expiry disabled |
| 2026-12-15 | Pending apt updates | 9–12 security updates showing at login; run `apt full-upgrade` node by node |
| 2026-12-20 | Phase 5 hardening | Attacker pods without API token; lab isolation tests passed |
| 2026-12-20 | etcd snapshot `pre-drill`; failure drill (k3s-2 off) passed | See Phase 6 notes |
| _pending_ | Rolling OS updates (drain → full-upgrade → reboot → uncordon) | 60–80 updates per node at last login |
