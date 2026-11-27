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
