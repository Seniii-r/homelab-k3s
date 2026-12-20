# Phase 2 — k3s HA control plane

**Goal:** three k3s servers with embedded etcd behind one floating API address (`192.168.0.10`).
**Needs:** Phase 1 done.
**Time:** ~1 hour.

← [Phase 1](01-os-and-bios.md) · Next: [Phase 3 →](03-networking.md)

---

## 2.1 Bootstrap k3s-1

1. Generate a cluster token and store it in your password manager:
   ```bash
   openssl rand -hex 32
   ```
2. Create `/etc/rancher/k3s/config.yaml` (see [`manifests/k3s/config.example.yaml`](../manifests/k3s/config.example.yaml)):
   ```yaml
   cluster-init: true
   token: "<REDACTED>"
   tls-san:
     - 192.168.0.10
   disable:
     - servicelb
   flannel-iface: lan0
   ```
   ```bash
   sudo chmod 600 /etc/rancher/k3s/config.yaml
   ```
3. Install k3s (reads the config automatically):
   ```bash
   curl -sfL https://get.k3s.io | sh -
   sudo k3s kubectl get nodes
   ```

## 2.2 kube-vip (floating API IP)

1. RBAC into the auto-deploy folder:
   ```bash
   curl -sL https://kube-vip.io/manifests/rbac.yaml | sudo tee /var/lib/rancher/k3s/server/manifests/kube-vip-rbac.yaml > /dev/null
   ```
2. Generate the DaemonSet with a pinned version:
   ```bash
   export KVVERSION=<version>
   sudo k3s ctr image pull ghcr.io/kube-vip/kube-vip:$KVVERSION
   sudo k3s ctr run --rm --net-host ghcr.io/kube-vip/kube-vip:$KVVERSION vip /kube-vip manifest daemonset \
     --interface lan0 --address 192.168.0.10 --inCluster --taint \
     --controlplane --arp --leaderElection \
     | sudo tee /var/lib/rancher/k3s/server/manifests/kube-vip.yaml
   ```
3. Verify: kube-vip pod Running, `ip -br a show lan0` shows `192.168.0.10/32`, VIP answers ping from the PC.

Copies of both files: [`manifests/kube-vip/`](../manifests/kube-vip/).

## 2.3 Join k3s-2, then k3s-3 (one at a time)

Same config on both — [`manifests/k3s/config.join.example.yaml`](../manifests/k3s/config.join.example.yaml). Joins via the VIP ([decision 009](decisions.md)); `tls-san` and `disable` must match k3s-1.

```bash
sudo mkdir -p /etc/rancher/k3s
sudo nano /etc/rancher/k3s/config.yaml      # paste the join config + real token
sudo chmod 600 /etc/rancher/k3s/config.yaml
curl -sfL https://get.k3s.io | sh -
```

Wait for `Ready` in `kubectl get nodes` before joining the next one.

## 2.4 kubectl from the PC

```powershell
winget install Kubernetes.kubectl
```

On k3s-1:

```bash
sudo cp /etc/rancher/k3s/k3s.yaml ~/k3s.yaml && sudo chown seni: ~/k3s.yaml
```

On the PC:

```powershell
New-Item -ItemType Directory -Force $HOME\.kube
scp k3s-1:k3s.yaml $HOME\.kube\config
notepad $HOME\.kube\config     # server: https://127.0.0.1:6443 -> https://192.168.0.10:6443
```

Then `rm ~/k3s.yaml` on k3s-1.

> ⚠️ The kubeconfig is full cluster-admin. Never copy it into this repo.

## 2.5 Failover test

1. `ping 192.168.0.10 -t` from the PC.
2. Find the VIP holder:
   ```powershell
   kubectl -n kube-system get lease plndr-cp-lock -o jsonpath="{.spec.holderIdentity}"
   ```
3. `sudo poweroff` on that node.
4. Ping drops a few replies then recovers; `kubectl get nodes` keeps answering; the dead node turns `NotReady` after ~40–60 s (`kubectl get nodes -w`).
5. Power it back on → `Ready`. The VIP stays where it moved (kube-vip doesn't preempt).

## ✅ Done when

3 nodes `Ready` as `control-plane,etcd`, and `kubectl` from the PC still works with the VIP holder powered off.

## Notes / problems hit

### 2026-11-27: k3s-1 bootstrapped, kube-vip live

- Installed k3s v1.37.2+k3s1 on k3s-1 using `/etc/rancher/k3s/config.yaml` instead of CLI flags ([decision 008](decisions.md#008)).
- kube-vip DaemonSet deployed via the k3s auto-deploy folder; VIP bound on `lan0`.

```
$ sudo k3s kubectl get nodes
NAME    STATUS   ROLES                AGE   VERSION
k3s-1   Ready    control-plane,etcd   12m   v1.37.2+k3s1

$ sudo k3s kubectl get pods -n kube-system | grep kube-vip
kube-vip-ds-fd7sd   1/1   Running   0   2m13s

$ ip -br a show lan0
lan0   UP   192.168.0.11/24 metric 100 192.168.0.10/32 fe80::xx:xx/64
```

Ping from workstation to 192.168.0.10: 4/4 replies, 1–3 ms.

`helm-install-*` pods showing `Completed` is expected (one-shot Traefik/Gateway API install jobs).


### 2026-11-27: k3s-2 and k3s-3 joined

- Joined k3s-2, then k3s-3 (one at a time) using `manifests/k3s/config.join.example.yaml`, via the VIP.
- All three are control-plane + etcd; kube-vip running on each.

```
$ sudo k3s kubectl get nodes
NAME    STATUS   ROLES                AGE     VERSION
k3s-1   Ready    control-plane,etcd   104m    v1.37.2+k3s1
k3s-2   Ready    control-plane,etcd   2m35s   v1.37.2+k3s1
k3s-3   Ready    control-plane,etcd   61s     v1.37.2+k3s1

$ sudo k3s kubectl get pods -n kube-system -o wide | grep kube-vip
kube-vip-ds-5wq9j   1/1   Running   0   2m37s   192.168.0.12   k3s-2
kube-vip-ds-fd7sd   1/1   Running   0   95m     192.168.0.11   k3s-1
kube-vip-ds-ltz9g   1/1   Running   0   63s     192.168.0.13   k3s-3
```

Note: `kubectl` works on every server node. Each one runs its own API server and has an admin kubeconfig.


### 2026-11-27: Failover test passed ✅ Phase 2 complete

- kubectl set up on the workstation, pointed at the VIP.
- Powered off k3s-1 (VIP holder). Ping to 192.168.0.10 kept responding; VIP moved to **k3s-2** (lease `plndr-cp-lock` and `ip -br a show lan0` on k3s-2).
- `kubectl get nodes` kept working. k3s-1 stayed `Ready` for ~1 min (node-monitor grace period), then flipped to `NotReady`.
- Powered k3s-1 back on → `Ready`. VIP stayed on k3s-2 (no preemption, by design).
- On the VIP holder, the VIP shows as `192.168.0.10/32 ... deprecated`. Intentional: the node won't use it as a source address for its own outbound traffic.
