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
