### Bootstrap k3s-1

1. Generate a cluster token and store it in your password manager:
   ```
   openssl rand -hex 32
   ```
2. Create `/etc/rancher/k3s/config.yaml` (see `manifests/k3s/config.k3s-1.example.yaml`):
   ```yaml
   cluster-init: true
   token: "<REDACTED>"
   tls-san:
     - 192.168.0.10
   disable:
     - servicelb
   flannel-iface: lan0
   ```
   ```
   sudo chmod 600 /etc/rancher/k3s/config.yaml
   ```
3. Install k3s (reads the config automatically):
   ```
   curl -sfL https://get.k3s.io | sh -
   sudo k3s kubectl get nodes
   ```

### Deploy kube-vip (control-plane VIP)

1. RBAC into the auto-deploy folder:
   ```
   curl -sL https://kube-vip.io/manifests/rbac.yaml | sudo tee /var/lib/rancher/k3s/server/manifests/kube-vip-rbac.yaml > /dev/null
   ```
2. Generate the DaemonSet with the pinned version:
   ```
   export KVVERSION=<version>
   sudo k3s ctr image pull ghcr.io/kube-vip/kube-vip:$KVVERSION
   sudo k3s ctr run --rm --net-host ghcr.io/kube-vip/kube-vip:$KVVERSION vip /kube-vip manifest daemonset \
     --interface lan0 --address 192.168.0.10 --inCluster --taint \
     --controlplane --arp --leaderElection \
     | sudo tee /var/lib/rancher/k3s/server/manifests/kube-vip.yaml
   ```
3. Verify: the kube-vip pod is Running, `lan0` shows `192.168.0.10/32`, and the VIP answers ping from another machine.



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


