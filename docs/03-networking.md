# Phase 3 — Networking (MetalLB + Tailscale)

**Goal:** services get real LAN IPs from `192.168.0.20–29`, and the whole LAN is reachable from anywhere over Tailscale.
**Needs:** Phase 2 done, Helm on your PC, a Tailscale account.
**Time:** ~1 hour.

← [Phase 2](02-k3s-ha.md) · Next: [Phase 4 →](04-storage.md)

---

## 3.1 Install MetalLB

```bash
helm repo add metallb https://metallb.github.io/metallb
helm repo update
helm install metallb metallb/metallb -n metallb-system --create-namespace
kubectl -n metallb-system wait --for=condition=ready pod --all --timeout=120s
```

## 3.2 Address pool

Apply [`manifests/metallb/pool.yaml`](../manifests/metallb/pool.yaml):

```bash
kubectl apply -f manifests/metallb/pool.yaml
```

## 3.3 Check Traefik got the endpoint IP

k3s ships Traefik as the ingress controller. With servicelb off, MetalLB now gives it an IP:

```bash
kubectl get svc -n kube-system traefik
# EXTERNAL-IP should be 192.168.0.20
```

If it picked a different `.2x` address, that's fine — pin it with the annotation `metallb.universe.tf/loadBalancerIPs: 192.168.0.20` via a k3s HelmChartConfig (see [troubleshooting](troubleshooting.md)).

## 3.4 Test service

```bash
kubectl create deployment hello --image=nginxdemos/hello
kubectl expose deployment hello --type=LoadBalancer --port=80
kubectl get svc hello     # note the EXTERNAL-IP
curl http://<EXTERNAL-IP>
```

## 3.5 Tailscale on all three nodes

On each node:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
```

On **k3s-3** (no subnet routing):

```bash
sudo tailscale up
```

On **k3s-1 and k3s-2** (subnet routers — k3s-2 is the backup). Linux needs IP forwarding turned on first:

```bash
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-tailscale.conf
echo 'net.ipv6.conf.all.forwarding = 1' | sudo tee -a /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf

sudo tailscale up --advertise-routes=192.168.0.0/24
```

Then in the Tailscale admin console → **Machines** → each of k3s-1 and k3s-2 → **Edit route settings** → approve `192.168.0.0/24`.

While you're there, **disable key expiry** on all three nodes so they don't drop off the tailnet in 180 days.

## ✅ Done when

1. The test service has a `192.168.0.2x` IP.
2. On your phone, **Wi-Fi off**, Tailscale on → open `http://<EXTERNAL-IP>` → the nginx hello page loads.
3. Clean up: `kubectl delete deploy,svc hello`

## Notes / problems hit

### MetalLB

1. Install (pinned version):
   ```powershell
   kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/<version>/config/manifests/metallb-native.yaml
   kubectl wait -n metallb-system --for=condition=ready pod --selector=app=metallb --timeout=120s
   ```
2. Pool + L2 advertisement on `lan0`: `kubectl apply -f manifests/metallb/pool.yaml`
3. Pin Traefik to .20: `kubectl apply -f manifests/k3s/traefik-config.yaml`
4. Test:
   ```powershell
   kubectl create deployment nginx-test --image=nginx
   kubectl expose deployment nginx-test --type=LoadBalancer --port=80
   kubectl get svc nginx-test    # expect 192.168.0.21
   ```

<!-- -->
