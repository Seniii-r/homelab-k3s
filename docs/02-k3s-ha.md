# Phase 2 — k3s HA Control Plane

**Goal:** a 3-server k3s cluster with embedded etcd and one floating API address (`192.168.0.10`).
**Needs:** Phase 1 done.
**Time:** ~1 hour.

← [Phase 1](01-os-and-bios.md) · Next: [Phase 3 →](03-networking.md)

---

## 2.1 Generate a cluster token

On your PC (keep this out of Git — store it in a password manager):

```bash
openssl rand -hex 32
```

Below, `<TOKEN>` means this value.

## 2.2 First server (k3s-1)

```bash
curl -sfL https://get.k3s.io | K3S_TOKEN=<TOKEN> sh -s - server \
  --cluster-init \
  --tls-san 192.168.0.10 \
  --disable servicelb
```

- `--cluster-init` starts embedded etcd.
- `--tls-san 192.168.0.10` puts the VIP in the API certificate so kubectl trusts it.
- `--disable servicelb` turns off k3s's built-in load balancer, because MetalLB replaces it in Phase 3.

Check:

```bash
sudo k3s kubectl get nodes
```

## 2.3 Join k3s-2 and k3s-3

On each:

```bash
curl -sfL https://get.k3s.io | K3S_TOKEN=<TOKEN> sh -s - server \
  --server https://192.168.0.11:6443 \
  --tls-san 192.168.0.10 \
  --disable servicelb
```

Back on k3s-1:

```bash
sudo k3s kubectl get nodes
# NAME    STATUS   ROLES                       AGE
# k3s-1   Ready    control-plane,etcd,master   ...
# k3s-2   Ready    control-plane,etcd,master   ...
# k3s-3   Ready    control-plane,etcd,master   ...
```

## 2.4 kube-vip (floating API IP)

On k3s-1. First find the network interface name (e.g. `eno1`, `enp0s31f6`):

```bash
ip -br a | grep 192.168.0.11
```

> ⚠️ The 7340's USB-C adapter likely has a **different interface name** from the others (e.g. `enx<mac>`). kube-vip needs one name that works on all nodes — see the note at the end of this section.

Apply RBAC and generate the DaemonSet:

```bash
export VIP=192.168.0.10
export INTERFACE=eno1    # your interface name
export KVVERSION=$(curl -sL https://api.github.com/repos/kube-vip/kube-vip/releases | grep -m1 '"tag_name"' | cut -d '"' -f4)

sudo k3s kubectl apply -f https://kube-vip.io/manifests/rbac.yaml

sudo ctr image pull ghcr.io/kube-vip/kube-vip:$KVVERSION
sudo ctr run --rm --net-host ghcr.io/kube-vip/kube-vip:$KVVERSION vip /kube-vip \
  manifest daemonset \
  --interface $INTERFACE \
  --address $VIP \
  --inCluster \
  --taint \
  --controlplane \
  --arp \
  --leaderElection \
  | sudo tee /var/lib/rancher/k3s/server/manifests/kube-vip.yaml
```

k3s auto-applies anything in `/var/lib/rancher/k3s/server/manifests/`. Copy the generated file into this repo at `manifests/kube-vip/kube-vip.yaml`.

Check:

```bash
sudo k3s kubectl get ds -n kube-system kube-vip-ds
ping 192.168.0.10
```

**Different interface names:** if k3s-2's name differs, either rename interfaces with a netplan `set-name` match on MAC so all three match (e.g. all `lan0`), or drop `--interface` and use `--autoInterface` (check your kube-vip version supports it). Write down which you chose.

## 2.5 kubectl from your PC

```bash
scp k3s-1:/etc/rancher/k3s/k3s.yaml ~/.kube/homelab.yaml
```

On k3s-1 the file is root-only; if `scp` is denied, run `sudo cat /etc/rancher/k3s/k3s.yaml` and paste it instead.

Edit `~/.kube/homelab.yaml` and change `server: https://127.0.0.1:6443` to `server: https://192.168.0.10:6443`.

```bash
export KUBECONFIG=~/.kube/homelab.yaml
kubectl get nodes
```

> 🔒 Never commit this file — it is full admin access to the cluster. It's in `.gitignore`.

## ✅ Done when

1. `kubectl get nodes` shows 3 `Ready` nodes.
2. Power off k3s-1 (`ssh k3s-1 sudo poweroff`), wait ~30 s, and `kubectl get nodes` **still answers** through the VIP.
3. Power k3s-1 back on and it rejoins as `Ready`.

Record the result of the failover test (how many seconds the API was down):

| Test | Result |
|---|---|
| VIP failover with k3s-1 off | |

## Notes / problems hit

<!-- -->
