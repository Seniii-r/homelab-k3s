# Phase 5 — Workloads

**Goal:** an always-on devbox, an on-demand Kali desktop, and an isolated pentest lab.
**Needs:** Phases 1–4 done.
**Time:** ~1–2 hours.

← [Phase 4](04-storage.md) · Next: [Phase 6 →](06-final-checks.md)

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

An SSH box (`linuxserver/openssh-server`, Alpine) with its home (`/config`) on a 10Gi Longhorn volume, so it survives a node failure. Its ServiceAccount may only get/list/watch/scale Deployments and get/list/watch pods in `workspace` and `lab`; that powers the `gui` / `lab` aliases. Everything else (nodes, `exec`, other namespaces) is `Forbidden` on purpose.

1. Put your public key in a Secret (the image writes it to `authorized_keys`):

```powershell
kubectl -n workspace create secret generic devbox-ssh-key --from-file=PUBLIC_KEY=$HOME\.ssh\For_kube_laptops.pub
```

2. Apply:

```powershell
kubectl apply -f manifests/workspace/devbox.yaml
kubectl -n workspace get pvc,pods,svc     # PVC Bound, pod Running, EXTERNAL-IP 192.168.0.21
```

3. Add to `~/.ssh/config` on the PC, then `ssh devbox`:

```
Host devbox
    HostName 192.168.0.21
    User seni
    IdentityFile ~/.ssh/For_kube_laptops
    IdentitiesOnly yes
```

4. Inside the devbox (only `/config` persists; tools go in `~/bin`):

```bash
mkdir -p ~/bin
curl -Lo ~/bin/kubectl "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x ~/bin/kubectl
curl -sLo ~/.aliases.sh https://raw.githubusercontent.com/Seniii-r/homelab-k3s/main/scripts/aliases.sh
echo 'export PATH=$HOME/bin:$PATH; source ~/.aliases.sh' >> ~/.bashrc
echo 'export KUBERNETES_SERVICE_HOST=kubernetes.default.svc KUBERNETES_SERVICE_PORT=443' >> ~/.bashrc
echo '[ -f ~/.bashrc ] && . ~/.bashrc' >> ~/.profile
```

- SSH starts a **login** shell, which reads `~/.profile`, not `~/.bashrc`; the last line makes it load `.bashrc`.
- sshd gives each login a clean environment, so the pod's `KUBERNETES_SERVICE_*` variables are missing and kubectl falls back to `localhost:8080`. Setting them puts kubectl in in-cluster mode (ServiceAccount token, default namespace `workspace`).

5. Check (fresh login):

```bash
which kubectl            # /config/bin/kubectl
kubectl get deploy       # devbox
kubectl -n lab get deploy
kubectl get nodes        # Forbidden (least privilege working)
```

**VS Code:** Remote-SSH → host `devbox`.

## 5.3 Kali desktop (on demand)

Browser desktop: `lscr.io/linuxserver/kali-linux` (KDE Plasma 6, streamed by Selkies), pinned to k3s-2, **0 replicas by default**. No GPU: Plasma renders in software and Selkies encodes with x264, so expect some CPU use while a browser is connected.

The container runs with **AppArmor unconfined** (`securityContext.appArmorProfile: Unconfined`). Under containerd's default profile Plasma never finishes starting and the browser shows a black screen (see [troubleshooting](troubleshooting.md#kali-desktop-black-screen-plasma-never-starts) and [decision 015](decisions.md)). It's still not privileged and has no extra capabilities. A small start-up script (ConfigMap `kali-desktop-init`, run from `/custom-cont-init.d`) removes `cap_net_admin` from nmap's file capabilities so nmap runs without adding `NET_ADMIN` to the pod ([troubleshooting](troubleshooting.md#nmap-in-the-kali-desktop-operation-not-permitted)).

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

`kubectl apply` resets the desktop to 0 replicas (that's what the manifest says), so after any re-apply start it again with `gui up` or `kubectl -n workspace scale deploy/desktop --replicas=1`.

3. From the devbox: `gui up`, wait ~2 min (the first boot on a new volume is slower), open `https://192.168.0.22:3001` (accept the self-signed cert) and log in with the secret's user/password. `gui down` when finished.

4. Check it came up properly. Both `plasmashell` and a window manager (`kwin_wayland`, or `kwin_x11` in X11 mode) should be in the list:

```powershell
kubectl -n workspace exec deploy/desktop -- ps -eo etime,pcpu,rss,comm --sort=-rss | Select-Object -First 8
```

## 5.4 Pentest lab

Policy first, so the targets are never reachable without it:

```powershell
kubectl apply -f manifests/lab/networkpolicy.yaml
kubectl apply -f manifests/lab/targets.yaml
kubectl -n lab get deploy,svc,networkpolicy   # 3 deploys at 0/0, 3 ClusterIP services, 3 policies
```

Targets are `ClusterIP` only: no LoadBalancer IP, no ingress. The NetworkPolicies (enforced by k3s's kube-router):

- deny all traffic in `lab` by default,
- allow ingress **only** from pods labelled `role: attacker` in `workspace` (desktop and kali-cli),
- allow egress **only** to other pods in `lab`.

Both Kali Deployments set `automountServiceAccountToken: false`, so nothing run from Kali holds a Kubernetes API credential ([decision 016](decisions.md)).

From the devbox: `lab up` to start targets (first start pulls three images, a few minutes), `lab down` to stop.

| Target | URL (from Kali) |
|---|---|
| DVWA | `http://dvwa.lab.svc.cluster.local` (login `admin` / `password`, then **Create / Reset Database**) |
| Juice Shop | `http://juice-shop.lab.svc.cluster.local:3000` |
| WebGoat | `http://webgoat.lab.svc.cluster.local:8080/WebGoat` |

## 5.5 Verify the isolation

**a) Attacker → target** (should work):

```powershell
kubectl -n workspace exec deploy/kali-cli -- curl -s -o /dev/null -w '%{http_code}\n' http://dvwa.lab.svc.cluster.local
# → 302
```

**b) Devbox → target** (should fail; not labelled attacker):

```bash
curl -m 5 http://dvwa.lab.svc.cluster.local
# → Could not connect (kube-router rejects, so it fails at once rather than timing out)
```

**c) Target → internet and LAN** (should fail). DVWA has no curl, so use bash's `/dev/tcp`; IPs avoid DNS:

```powershell
kubectl -n lab exec deploy/dvwa -- timeout 5 bash -c 'echo > /dev/tcp/1.1.1.1/443'
echo "internet exit code: $LASTEXITCODE"     # non-zero
kubectl -n lab exec deploy/dvwa -- timeout 5 bash -c 'echo > /dev/tcp/192.168.0.11/22'
echo "LAN exit code: $LASTEXITCODE"          # non-zero
```

**d)** From the Kali desktop's Firefox, DVWA loads.

## 5.6 Clip app (on demand, not tested yet)

Turns long videos into captioned vertical clips ([clip-app-starter](https://github.com/shevanperera34/clip-app-starter)). Separate from the devbox, pinned to k3s-2, **0 replicas by default**, no Kubernetes API token. It runs on the CPU.

1. Optional: store an Anthropic key. Without it, the app picks clips by sound and cuts only. Run this in PowerShell, which asks for the key so it stays out of the command history:

```powershell
$key = Read-Host "Anthropic key"
kubectl -n workspace create secret generic clip-app-keys --from-literal=ANTHROPIC_API_KEY=$key
```

2. Apply, start, and follow the first start (it installs everything, so it takes several minutes):

```powershell
kubectl apply -f manifests/workspace/clip-app.yaml
kubectl -n workspace scale deploy/clip-app --replicas=1
kubectl -n workspace logs deploy/clip-app -f
```

3. Open it. The app refuses anything but localhost, so it has no LAN address; keep the local port at 5174:

```powershell
kubectl -n workspace port-forward deploy/clip-app 5174:5174     # then http://127.0.0.1:5174
```

4. Stop it: `kubectl -n workspace scale deploy/clip-app --replicas=0`. Videos and clips stay on the volume.

- The *Open folder* buttons do nothing in a pod. Upload videos in the browser, and save a finished clip from its player (right-click → *Save video as*).
- Captions ask for the Arial Black font, which the image doesn't have, so they will look different than on Windows.

## ✅ Done when

1. SSH to the devbox works **from outside the house** (phone hotspot + Tailscale).
2. `gui up` brings up the Kali desktop in the browser.
3. You can load DVWA from inside the Kali desktop.
4. All three isolation checks in 5.5 behave as expected.

## Notes / problems hit

<!-- -->

**2026-12-20: Kali desktop black screen (5.3).** Streaming worked, but KDE never got past startup: in Wayland mode it showed "Waiting for stream..." or a black screen, in X11 mode the splash and then black. KDE's output goes to `/dev/null` in the image's `/defaults/startwm*.sh`, so the clue came from running a second Plasma session by hand on a private display (`Xvfb :5` + `startplasma-x11`, output to a file):

```
org.kde.plasma.session: process job  "kcminit_startup" finished with exit code  0
qt.qpa.services: Failed to register with host portal QDBusError("org.freedesktop.DBus.Error.NoReply", ...)
```

then nothing: `kded6` exited silently and `plasma_session` waited for it forever, so `kwin` and `plasmashell` never started. Every process was labelled `cri-containerd.apparmor.d (enforce)`, and even `gdb` couldn't trace its own child (`ptrace: Permission denied`). Setting `appArmorProfile: Unconfined` alone fixed it (seccomp was already off: `Seccomp: 0`). About 90 s after `gui up`:

```
ELAPSED %CPU   RSS COMMAND
  01:30 12.9 587936 plasmashell
  01:31  3.2 216264 kwin_wayland
  01:30  0.1 78188 kded6
```

Wayland (the image default) works once AppArmor is fixed, so the `PIXELFLUX_WAYLAND=false` and `SELKIES_DEBUG` test settings were removed. The exact AppArmor rule that KDE trips wasn't identified; on k3s-2, `sudo journalctl -k | grep DENIED` while the desktop starts would show it.


**2026-12-20: Devbox up (5.2).** PVC Bound, `192.168.0.21`, key-only SSH. kubectl needed two fixes (login shell skips `.bashrc`; SSH sessions lack `KUBERNETES_SERVICE_*`), and the role needed `watch` for `-w`. Least privilege confirmed:

```
$ kubectl get nodes
Error from server (Forbidden): nodes is forbidden: User "system:serviceaccount:workspace:devbox" cannot list resource "nodes" ...
```

**2026-12-20: Lab up, isolation verified (5.4–5.5).**

```
a) kali-cli -> dvwa:            302
b) devbox -> dvwa:              curl: (7) Failed to connect to dvwa.lab.svc.cluster.local:80 after 227 ms
c) dvwa -> 1.1.1.1:443:         Connection refused, exit code 1
   dvwa -> 192.168.0.11:22:     Connection refused, exit code 1
d) DVWA setup page loads in Firefox inside the Kali desktop
```

**2026-12-20: Remote check.** Phone on cellular + Tailscale opened the Kali desktop at `https://192.168.0.22:3001`, which proves the off-site path to MetalLB IPs. Devbox SSH from off-site (PC on a phone hotspot, `ssh devbox hostname`) uses the same path and is the last check left.
