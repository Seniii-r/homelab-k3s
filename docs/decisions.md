# Design Decisions

Short records of why each choice was made. Add a new entry when something changes.

← [README](../README.md)

---

### 001 — k3s with 3 HA servers (embedded etcd)
**Decision:** all three nodes are control-plane + worker.
**Why:** 3 etcd members keep quorum through 1 node loss. k3s is light enough for 8 GB machines.
**Trade-off:** losing 2 nodes at once stops the cluster until one returns.

### 002 — kube-vip for the API, MetalLB for apps
**Decision:** kube-vip floats `192.168.0.10`; MetalLB hands out `192.168.0.20–29`.
**Why:** bare metal has no cloud load balancer. Both fail over to a surviving node within seconds.
**Trade-off:** k3s's built-in servicelb is disabled.

### 003 — Longhorn with 2 replicas
**Why:** volumes survive a node failure; 2 copies (not 3) saves disk on small SSDs.
**Trade-off:** losing both nodes holding a volume loses that volume — back up anything important.

### 004 — Tailscale, zero open ports
**Why:** remote access from anywhere with nothing exposed to the internet. Two subnet routers (k3s-1, k3s-2) so remote access survives one failure.

### 005 — GUI desktop scaled to 0 when idle
**Why:** the Kali desktop uses several GB of RAM; it only runs when asked for.

### 006 — Pentest lab is containers only, in its own namespace
**Why:** vulnerable apps are never reachable from the LAN, Tailscale, or the internet.

### 007 — Clip pipeline dropped
**Why:** out of scope for this build.

### 008: k3s configured via config.yaml, not CLI flags
**Date:** 2026-11-27
**Decision:** All k3s server settings live in `/etc/rancher/k3s/config.yaml`; the install is a bare `curl -sfL https://get.k3s.io | sh -`.
**Why:** Readable, survives reinstalls/upgrades, and can be versioned in `manifests/k3s/` with the token redacted. Flags baked into the systemd unit are easy to lose.
**Trade-off:** One more file to manage per node.

### 009: Secondary servers join via the VIP, not k3s-1's IP
**Date:** 2026-11-27
**Decision:** k3s-2/k3s-3 use `server: https://192.168.0.10:6443`.
**Why:** Joining (or re-joining after a rebuild) doesn't depend on k3s-1 being up. Requires the VIP in `tls-san`.
**Supersedes:** vision doc's `--server https://192.168.0.11:6443`.

### 010: Traefik pinned to 192.168.0.20 via MetalLB annotation
**Date:** 2026-12-01
**Decision:** HelmChartConfig ([`manifests/k3s/traefik-config.yaml`](../manifests/k3s/traefik-config.yaml)) sets `metallb.io/loadBalancerIPs: 192.168.0.20` on the Traefik Service.
**Why:** .20 is the cluster's single web entry point. Without pinning, the IP depends on which Service MetalLB sees first, so a reinstall could move it and break every URL.

### 011: Two Tailscale subnet routers, nodes don't accept routes
**Date:** 2026-12-15
**Decision:** k3s-1 and k3s-2 both advertise 192.168.0.0/24; k3s-3 is a plain node. No node runs `--accept-routes`.
**Why:** Two routers give automatic failover for remote access. Accepting routes on machines already on the LAN would send local traffic through the tunnel (routing loop).

### 012: Longhorn force-deletes pods on dead nodes
**Date:** 2026-12-20
**Decision:** `nodeDownPodDeletionPolicy: delete-both-statefulset-and-deployment-pod`.
**Why:** By default, pods on a dead node stay stuck Terminating and keep holding their RWO volume, so replacements never start, which defeats HA storage.

### 013: Longhorn is the only default StorageClass; CoreDNS runs 2 replicas
**Date:** 2026-12-15
**Why:** `local-path` is a folder on one node with no replicas, so its data dies with the node. One CoreDNS replica means a cluster-wide DNS outage if its node dies.
**Trade-off:** k3s manages both; an upgrade can reset them (post-upgrade checklist in [security.md](security.md)).

### 014: multipathd disabled instead of blacklisted
**Date:** 2026-12-15
**Why:** Single local disk per node, no SAN, so multipathd has nothing to do; turning it (and its socket) off is simpler than maintaining a blacklist.

### 015: Kali desktop runs with AppArmor unconfined
**Date:** 2026-12-20
**Decision:** `appArmorProfile: Unconfined` on the `desktop` container only, staying on the image's default Wayland session. Not privileged, no added capabilities, no GPU, seccomp left at the cluster default (off).
**Why:** KDE Plasma 6 never finishes starting under containerd's default AppArmor profile (black screen, see troubleshooting). Lifting AppArmor fixed it on its own; seccomp made no difference. The alternative, swapping to an XFCE webtop, would mean losing the Kali image.
**Trade-off:** One less layer between the desktop and the k3s-2 host. It's acceptable because the desktop is off by default (0 replicas), runs as UID 1000, and has no extra capabilities or host mounts. A tighter option for later: write a custom AppArmor profile from the `DENIED` lines on k3s-2 and use `type: Localhost`.

### 016: Attacker pods get no Kubernetes API token
**Date:** 2026-12-20
**Decision:** `automountServiceAccountToken: false` on `desktop` and `kali-cli`.
**Why:** Nothing in Kali needs the cluster API. Without the token, a tool or exploit run from Kali can't use a cluster credential.

### 017: Devbox ServiceAccount limited to scaling in workspace and lab
**Date:** 2026-12-20
**Decision:** a `deployment-scaler` ClusterRole (deployments get/list/watch/patch/update, pods get/list/watch) bound only in `workspace` and `lab` via RoleBindings. No `exec`, no nodes, no other namespaces.
**Why:** the devbox is reachable over SSH from the LAN and tailnet; if it's compromised, the blast radius is starting and stopping workloads, not the cluster.

### 018: etcd snapshots stay local for now
**Date:** 2026-12-20
**Decision:** keep k3s's default local snapshots (every 12 h, 5 kept, on each of the 3 servers) plus manual snapshots before risky changes.
**Why:** three nodes each holding copies covers single-disk loss at no cost.
**Trade-off:** a whole-site loss (fire, theft) loses them too. Off-site upload to S3-compatible storage is a later improvement.
