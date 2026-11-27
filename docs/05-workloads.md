# Phase 5 — Workloads

**Goal:** an always-on devbox, an on-demand Kali desktop, and an isolated pentest lab.
**Needs:** Phases 1–4 done.
**Time:** ~1–2 hours.

← [Phase 4](04-storage.md) · [README](../README.md)

---

## 5.1 Namespaces

```bash
kubectl apply -f manifests/namespaces.yaml
```

| Namespace | What runs there |
|---|---|
| `workspace` | devbox, Kali desktop, Kali CLI |
| `lab` | DVWA, Juice Shop, WebGoat (vulnerable targets) |

## 5.2 Devbox (always on)

An SSH box (`linuxserver/openssh-server`) with its home on a Longhorn volume, so it survives a node failure. Its ServiceAccount is allowed to scale deployments in `workspace` and `lab` — that's what powers the `gui` / `lab` aliases.

1. Edit [`manifests/workspace/devbox.yaml`](../manifests/workspace/devbox.yaml) and set `PUBLIC_KEY_URL` to `https://github.com/<your-username>.keys`.
2. Apply:

```bash
kubectl apply -f manifests/workspace/devbox.yaml
kubectl -n workspace get svc devbox     # EXTERNAL-IP 192.168.0.21
```

3. Connect:

```bash
ssh -p 22 seni@192.168.0.21
```

4. Inside the devbox, install kubectl into your home (persists on the volume) and load the aliases:

```bash
mkdir -p ~/bin
curl -Lo ~/bin/kubectl "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x ~/bin/kubectl
# copy scripts/aliases.sh from this repo to ~/.aliases.sh, then:
echo 'export PATH=$HOME/bin:$PATH; source ~/.aliases.sh' >> ~/.bashrc
```

kubectl picks up the pod's ServiceAccount automatically — no kubeconfig needed.

**VS Code:** Remote-SSH → add host `seni@192.168.0.21`.

## 5.3 Kali desktop (on demand)

Browser desktop via KasmVNC, pinned to k3s-2, **0 replicas by default**.

1. Create the login secret (don't commit the password):

```bash
kubectl -n workspace create secret generic kali-desktop-auth \
  --from-literal=CUSTOM_USER=seni \
  --from-literal=PASSWORD='<choose-one>'
```

2. Apply:

```bash
kubectl apply -f manifests/workspace/kali-desktop.yaml
kubectl apply -f manifests/workspace/kali-cli.yaml
```

3. From the devbox: `gui up`, wait ~1 min, open `https://192.168.0.22:3001` (accept the self-signed cert). `gui down` when finished.

## 5.4 Pentest lab

```bash
kubectl apply -f manifests/lab/targets.yaml
kubectl apply -f manifests/lab/networkpolicy.yaml
```

Targets are `ClusterIP` only — no LoadBalancer IP, no ingress. The NetworkPolicy:

- denies all traffic in `lab` by default,
- allows ingress **only** from pods labelled `role: attacker` in `workspace`,
- allows egress **only** to other pods in `lab`.

From the devbox: `lab up` to start targets, `lab down` to stop.

Target addresses (from Kali):

| Target | URL |
|---|---|
| DVWA | `http://dvwa.lab.svc.cluster.local` |
| Juice Shop | `http://juice-shop.lab.svc.cluster.local:3000` |
| WebGoat | `http://webgoat.lab.svc.cluster.local:8080/WebGoat` |

## 5.5 Verify the isolation

From the **Kali** pod (should work):

```bash
kubectl -n workspace exec deploy/kali-cli -- curl -s -o /dev/null -w '%{http_code}\n' http://dvwa.lab.svc.cluster.local
# → 200 or 302
```

From the **devbox** (should fail — it isn't labelled attacker):

```bash
curl -m 5 http://dvwa.lab.svc.cluster.local
# → timeout
```

From a **target** out to the internet (should fail):

```bash
kubectl -n lab exec deploy/dvwa -- curl -m 5 https://example.com   # use wget if the image lacks curl
# → timeout
```

## ✅ Done when

1. SSH to the devbox works **from outside the house** (phone hotspot + Tailscale).
2. `gui up` brings up the Kali desktop in the browser.
3. You can load DVWA from inside the Kali desktop.
4. All three isolation checks in 5.5 behave as expected.

## Notes / problems hit

<!-- -->
