# Homelab k3s Cluster

Three wired machines in my basement turned into one highly available **k3s** cluster, with a single entry point, an isolated pentest lab, and a coding box I can reach from anywhere over Tailscale. Any one machine can fail without taking the cluster down.

![Cluster architecture](docs/images/architecture.png)

## Build status

| Phase | Guide | Status |
|---|---|---|
| 1. OS and BIOS | [docs/01-os-and-bios.md](docs/01-os-and-bios.md) | ✅ Done |
| 2. k3s HA control plane | [docs/02-k3s-ha.md](docs/02-k3s-ha.md) | ✅ Done |
| 3. Networking (MetalLB + Tailscale) | [docs/03-networking.md](docs/03-networking.md) | ✅ Done |
| 4. Storage (Longhorn) | [docs/04-storage.md](docs/04-storage.md) | ✅ Done |
| 5. Workloads (devbox, desktop, lab) | [docs/05-workloads.md](docs/05-workloads.md) | 🟨 Built and tested; off-site SSH check left |
| 6. Final checks (snapshots, failure drill, updates) | [docs/06-final-checks.md](docs/06-final-checks.md) | 🟨 Snapshots + failure drill done; rolling OS updates left |

## Coming next

- Rolling OS updates across the three nodes (Phase 6.4) and the off-site devbox SSH check
- Off-site etcd snapshot copies; a custom AppArmor profile for the Kali desktop instead of Unconfined
- A write-up on how Tailscale connects to this network through NAT: what STUN reports, when hole punching gives a direct path, and when traffic falls back to DERP, with packet captures
- Bug-report style entries in [docs/troubleshooting.md](docs/troubleshooting.md) for real problems hit during the build


## Stack

| Layer | Choice | Why |
|---|---|---|
| OS | Ubuntu Server 26.04 LTS (minimized) | LTS support, small footprint |
| Orchestration | k3s, 3 HA servers, embedded etcd | Lightweight; survives 1 node loss |
| API endpoint | kube-vip (VIP `192.168.0.10`) | One API address that floats between nodes |
| App endpoints | MetalLB (`192.168.0.20–29`) + Traefik | LoadBalancer IPs on bare metal |
| Storage | Longhorn, 2 replicas | Volumes survive a node failure |
| Remote access | Tailscale subnet router | Zero router ports opened |
| GUI | KasmVNC Kali desktop, scaled to 0 when idle | Saves RAM until needed |
| Pentest lab | Containers in an isolated namespace | Default-deny NetworkPolicy |

More detail on each choice: [docs/decisions.md](docs/decisions.md).

## Hardware

| Hostname | Machine | CPU / RAM | Role |
|---|---|---|---|
| k3s-1 | Dell OptiPlex 5050 SFF | i5 / 8 GB | Server + worker; first node |
| k3s-2 | Dell Latitude 7340 | i7 / 16 GB | Server + main worker (GUI desktop, Kali) |
| k3s-3 | Dell Latitude 5410 | i5 / 8 GB | Server + light worker |

All wired:  16-port switch → ~32 GB RAM total, ~35 W at idle.

## Network plan

| Address | Purpose | Set by |
|---|---|---|
| 192.168.0.10 | Cluster API VIP | kube-vip |
| 192.168.0.11–13 | k3s-1, k3s-2, k3s-3 | Router DHCP reservation |
| 192.168.0.20 | Traefik ingress (the "one endpoint") | MetalLB |
| 192.168.0.21 | Devbox SSH | MetalLB |
| 192.168.0.22 | Kali desktop (KasmVNC) | MetalLB |
| 192.168.0.23–29 | Spare | MetalLB |

All cluster addresses sit below the router's DHCP pool (starts at `.100`). No port forwards.

## Repo layout

```
.
├── README.md                 ← you are here
├── docs/
│   ├── 01-os-and-bios.md     ← step-by-step guides, one per phase
│   ├── 02-k3s-ha.md
│   ├── 03-networking.md
│   ├── 04-storage.md
│   ├── 05-workloads.md
│   ├── 06-final-checks.md
│   ├── security.md           ← hardening + device health
│   ├── decisions.md          ← why each tool was picked
│   ├── troubleshooting.md    ← problems hit and how they were fixed
│   └── images/
├── manifests/                ← every YAML applied to the cluster
│   ├── k3s/                  ← k3s configs (token redacted), Traefik pin
│   ├── netplan/
│   ├── kube-vip/
│   ├── metallb/
│   ├── longhorn/
│   ├── workspace/
│   └── lab/
└── scripts/
    └── aliases.sh            ← gui up/down, lab up/down
```

## Quick reference

```bash
kubectl get nodes -o wide          # all 3 should be Ready
kubectl get svc -A | grep LoadBalancer
gui up / gui down                  # start/stop Kali desktop
lab up / lab down                  # start/stop pentest targets
```

## Disclaimer

The `lab` namespace runs intentionally vulnerable apps (DVWA, Juice Shop, WebGoat). They are never exposed outside the cluster. Only attack what runs inside `lab`.
