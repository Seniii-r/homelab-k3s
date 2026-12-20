# Phase 3 — Networking (MetalLB + Tailscale)

**Goal:** services get real LAN IPs from `192.168.0.20–29`, and the whole LAN is reachable from anywhere over Tailscale.
**Needs:** Phase 2 done, kubectl on your PC, a Tailscale account.
**Time:** ~1 hour.

← [Phase 2](02-k3s-ha.md) · Next: [Phase 4 →](04-storage.md)

---

## 3.1 Install MetalLB (pinned version)

```powershell
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.16.2/config/manifests/metallb-native.yaml
kubectl wait -n metallb-system --for=condition=ready pod --selector=app=metallb --timeout=120s
kubectl get pods -n metallb-system -o wide     # 1 controller + 3 speakers
```

## 3.2 Address pool on `lan0`

[`manifests/metallb/pool.yaml`](../manifests/metallb/pool.yaml): `IPAddressPool` for `192.168.0.20–29` plus an `L2Advertisement` restricted to `lan0`.

```powershell
kubectl apply -f manifests/metallb/pool.yaml
```

## 3.3 Traefik on .20 (pinned)

Traefik (k3s's ingress) was `<pending>` since servicelb is disabled; MetalLB gives it the first free IP. Pin it so a reinstall can't move it ([decision 010](decisions.md)):

```powershell
kubectl apply -f manifests/k3s/traefik-config.yaml
kubectl get svc -n kube-system traefik          # EXTERNAL-IP 192.168.0.20
```

## 3.4 Test service

```powershell
kubectl create deployment nginx-test --image=nginx
kubectl expose deployment nginx-test --type=LoadBalancer --port=80
kubectl get svc nginx-test                      # expect 192.168.0.21
```

Open `http://192.168.0.21` → "Welcome to nginx!".

## 3.5 Tailscale on all three nodes

```bash
curl -fsSL https://tailscale.com/install.sh | sh
```

On **k3s-1 and k3s-2** (subnet routers) turn on forwarding, then join:

```bash
printf 'net.ipv4.ip_forward = 1\nnet.ipv6.conf.all.forwarding = 1\n' | sudo tee /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf
sudo tailscale up --advertise-routes=192.168.0.0/24
```

On **k3s-3**: `sudo tailscale up`

Do **not** use `--accept-routes` on the nodes: they're already on the LAN, so it would create a routing loop. The health-check warning "Some peers are advertising routes but --accept-routes is false" is expected ([decision 011](decisions.md)).

Admin console → **Machines**:
- k3s-1 and k3s-2 → **Edit route settings** → approve `192.168.0.0/24`.
- All three nodes → **Disable key expiry** (keep expiry on for phones/laptops).

## ✅ Done when

1. Phone: **Wi-Fi off**, Tailscale on → `http://192.168.0.21` loads.
2. Clean up:
   ```powershell
   kubectl delete svc nginx-test
   kubectl delete deployment nginx-test
   ```

> Anything with a MetalLB IP is reachable by every device on the LAN and the tailnet. Lab targets never get one.

## Notes / problems hit

### 2026-12-01: MetalLB live

- Installed MetalLB v0.16.2 (native manifest). Pool `192.168.0.20–29`, L2 announcements restricted to `lan0`.
- Traefik immediately took 192.168.0.20 (it had been `<pending>` since servicelb was disabled). Pinned via HelmChartConfig annotation.
- Test nginx deployment got .21 and loads in the browser.

```
$ kubectl get svc -n kube-system traefik
NAME      TYPE           CLUSTER-IP      EXTERNAL-IP    PORT(S)                      AGE
traefik   LoadBalancer   10.43.143.229   192.168.0.20   80:32103/TCP,443:32681/TCP   4d3h

$ kubectl get svc nginx-test
NAME         TYPE           CLUSTER-IP     EXTERNAL-IP    PORT(S)        AGE
nginx-test   LoadBalancer   10.43.216.154  192.168.0.21   80:31283/TCP   10s
```

### 2026-12-15: Tailscale live ✅ Phase 3 complete

- Tailscale 1.106.5 on all 3 nodes. k3s-1 + k3s-2 advertise `192.168.0.0/24` (HA subnet routers), routes approved.
- Phone on cellular reached `http://192.168.0.21` through the tailnet (nginx-test recreated for the test, then deleted). Zero router ports open.

```
$ tailscale status
100.82.124.xx    k3s-1   <account>   linux   -
100.76.116.xxx   k3s-2   <account>   linux   -
100.115.50.xxx   k3s-3   <account>   linux   -
```
