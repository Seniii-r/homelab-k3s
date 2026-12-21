# Troubleshooting

Problems hit during the build and how they were fixed. This is often the most useful page for anyone repeating the build — write entries as soon as you solve something.

← [README](../README.md)

---

## Template

```
### <Short description of the symptom>
**Phase:** <1–5>
**Symptom:** what you saw (paste the error)
**Cause:** what was actually wrong
**Fix:** commands / changes that solved it
```

---

## Known gotchas (check these first)

### Traefik got the wrong MetalLB IP
**Fix:** pin it with a HelmChartConfig ([`manifests/k3s/traefik-config.yaml`](../manifests/k3s/traefik-config.yaml)), applied with `kubectl apply -f`:

```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    service:
      annotations:
        metallb.io/loadBalancerIPs: 192.168.0.20
```

### Longhorn volumes stuck attaching on Ubuntu
**Cause:** `multipathd` claims the device.
**Fix:** `sudo systemctl disable --now multipathd.socket multipathd` — see [Phase 4.1](04-storage.md#41-node-prerequisites-all-three-nodes).

### kube-vip not answering on one node
**Cause:** interface name differs (often the 7340's USB-C adapter).
**Fix:** rename the NIC to `lan0` on every node — see [Phase 1.5](01-os-and-bios.md#15-rename-the-nic-to-lan0-all-nodes).

### Can't reach MetalLB IPs over Tailscale
**Check:** routes approved in the admin console; `ip_forward` enabled on the subnet routers.

---

## My entries

<!-- Add yours below -->

### Root LV only 100G after install
**Phase:** 1 · **Date:** 2026-11-26
**Symptom:** `lsblk` shows `ubuntu--vg-ubuntu--lv 100G` on a 238G/477G disk.
**Cause:** The installer's default LV size; it wasn't grown on the storage screen.
**Fix:** `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv` (online, safe), check with `df -h /`.

### authorized_keys empty after install
**Phase:** 1 · **Date:** 2026-11-27
**Symptom:** `cat ~/.ssh/authorized_keys` printed nothing; logins had been using the password all along.
**Cause:** The "import SSH identity from GitHub" step didn't happen during install.
**Fix:** Generated an ed25519 key on the PC, added the `.pub` line by hand, `chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys`, verified with `ssh -o PasswordAuthentication=no k3s-1 hostname` before turning passwords off.

### Push rejected: "fetch first"
**Phase:** 2 · **Date:** 2026-11-27
**Symptom:** `git push` from k3s-1 rejected: `! [rejected] main -> main (fetch first)`.
**Cause:** Edits made directly on github.com weren't in the k3s-1 clone.
**Fix:** `git pull --rebase` then `git push`. Set `git config --global pull.rebase true`, always pull before editing, avoid `--force` with multiple clones.

### kubectl "lookup vc: Try again"
**Phase:** 3 · **Date:** 2026-12-01
**Symptom:** `kubectl get -svc -n kube-system traefik` → `dial tcp: lookup vc`.
**Cause:** Typo `-svc`: kubectl parsed `-s vc` as `--server=vc`.
**Fix:** `kubectl get svc ...` (resource names never take a dash). Also: on a node kubectl needs `sudo` (admin kubeconfig is root-only).

### git add: "pathspec did not match any files"
**Phase:** 3 · **Date:** 2026-12-01
**Symptom:** `git add manifests/ docs/` from inside `docs\` failed; commit said nothing to commit.
**Cause:** git paths are relative to the current folder.
**Fix:** `cd` to the repo root (or `git add -A`), check `git status` before committing.

### Enabled open-iscsi instead of iscsid
**Phase:** 4 · **Date:** 2026-12-15
**Symptom:** `open-iscsi.service` stayed `inactive` ("start condition unmet"); `iscsid` still inactive.
**Cause:** `open-iscsi.service` only logs into saved targets at boot (there are none). Longhorn needs the `iscsid` daemon.
**Fix:** `sudo systemctl enable --now iscsid`; `systemctl is-active iscsid` → `active`.

### longhornctl download 404
**Phase:** 4 · **Date:** 2026-12-15
**Symptom:** `curl: (22) The requested URL returned error: 404`.
**Cause:** Variable set as `LHEVERSION` (and once with bad `export="..."` syntax) but used as `${LHVERSION}`, so the URL had `download//`. Also v1.13.1 didn't exist for the CLI.
**Fix:** `export LHVERSION=v1.13.0`, `echo $LHVERSION` before using it; prefix a command with `echo` to see its expansion.

### Longhorn preflight: namespace "longhorn-system" not found
**Phase:** 4 · **Date:** 2026-12-15
**Cause:** longhornctl runs its checker pods in Longhorn's namespace, which doesn't exist before install.
**Fix:** `kubectl create namespace longhorn-system` first.

### Longhorn preflight: "nfs is not loaded"
**Phase:** 4 · **Date:** 2026-12-15
**Cause:** `nfs-common` installs userspace tools only; Longhorn's checker wants the `nfs` kernel module loaded (RWX volumes).
**Fix:** Add `nfs` to `/etc/modules-load.d/longhorn.conf`; `sudo modprobe -a iscsi_tcp dm_crypt nfs`.

### Kali desktop black screen: Plasma never starts
**Phase:** 5 · **Date:** 2026-12-20
**Symptom:** Browser at `https://192.168.0.22:3001` connects and logs in, then shows "Waiting for stream..." (Wayland), a black screen with a cursor, or the KDE splash followed by black (X11). Inside the pod `kded6`/`kcminit_startup` sit at 0% CPU or vanish, and there's no `plasmashell` or `kwin`. Nothing useful in `kubectl logs`: the image sends KDE's output to `/dev/null`.
**Cause:** containerd's default AppArmor profile (`cri-containerd.apparmor.d`), which Kubernetes applies on Ubuntu hosts. `kded6` exits silently under it, and `plasma_session` waits for kded forever, so the window manager and shell never start. Not the GPU, the network, `/dev/shm`, memory or stale config. `docker run` (what linuxserver tests with) uses a different profile, which is why it works there.
**Fix:** In `manifests/workspace/kali-desktop.yaml`, under the container: `securityContext: { appArmorProfile: { type: Unconfined } }`. Apply, then `kubectl -n workspace scale deploy/desktop --replicas=1` (apply resets it to 0). Check with `cat /proc/1/attr/current` in the pod (should say `unconfined`) and look for `plasmashell` + `kwin_wayland` in `ps`. To see KDE's own errors when debugging, run a second session by hand on a spare display (`Xvfb :5` + `DISPLAY=:5 dbus-launch --exit-with-session startplasma-x11 > /tmp/plasma.log 2>&1`) as user `abc` (`s6-setuidgid abc`).

### nmap in the Kali desktop: "Operation not permitted"
**Phase:** 5 · **Date:** 2026-12-20
**Symptom:** `nmap` in Konsole prints `/usr/bin/nmap: 8: exec: /usr/lib/nmap/nmap: Operation not permitted`.
**Cause:** Kali ships nmap with file capabilities `cap_net_bind_service,cap_net_admin,cap_net_raw=eip`. The container's capability set has `NET_RAW` but not `NET_ADMIN`, and the kernel won't run a file that asks for a capability the container can't grant (`getcap /usr/lib/nmap/nmap`, `grep CapBnd /proc/1/status`).
**Fix:** Drop `cap_net_admin` from the file at every start: ConfigMap `kali-desktop-init` with `10-nmap-caps.sh` (`setcap cap_net_raw,cap_net_bind_service=eip /usr/lib/nmap/nmap`), mounted at `/custom-cont-init.d` with mode 0755 (linuxserver runs it as root before the desktop). SYN scans and OS detection only need `NET_RAW`. No capabilities added to the pod. Check: `kubectl -n workspace logs deploy/desktop | grep custom-init`.

### Devbox: kubectl "connection to the server localhost:8080 was refused"
**Phase:** 5 · **Date:** 2026-12-20
**Cause:** kubectl finds the in-cluster API via `KUBERNETES_SERVICE_HOST/PORT`, which Kubernetes sets on the container, but sshd starts each login with a clean environment.
**Fix:** `export KUBERNETES_SERVICE_HOST=kubernetes.default.svc KUBERNETES_SERVICE_PORT=443` in `~/.bashrc`.

### Devbox: "kubectl: command not found" after logging back in
**Phase:** 5 · **Date:** 2026-12-20
**Cause:** SSH starts a login shell, which reads `~/.profile`, not `~/.bashrc`, so `~/bin` wasn't on `PATH`.
**Fix:** `echo '[ -f ~/.bashrc ] && . ~/.bashrc' >> ~/.profile`. Remove duplicate `.bashrc` lines with `awk '!seen[$0]++'`.

### Devbox: "cannot watch resource pods"
**Phase:** 5 · **Date:** 2026-12-20
**Cause:** RBAC verbs are separate; the role had `get`/`list` but not `watch`, which `kubectl get -w` needs.
**Fix:** add `watch` to the `deployment-scaler` ClusterRole for pods and deployments.

### "lab up": error: no objects passed to scale
**Phase:** 5 · **Date:** 2026-12-20
**Cause:** `lab up` scales every Deployment in `lab`; the targets hadn't been applied yet.
**Fix:** apply `manifests/lab/networkpolicy.yaml` then `targets.yaml` from the PC first.

### Desktop disappears after kubectl apply
**Phase:** 5 · **Date:** 2026-12-20
**Cause:** the manifest says `replicas: 0`; `apply` makes the cluster match the file, undoing `gui up`.
**Fix:** after any apply, `gui up` or `kubectl -n workspace scale deploy/desktop --replicas=1`.

### iPhone Safari: "cannot parse response" on the Kali desktop
**Phase:** 6 · **Date:** 2026-12-20
**Symptom:** phone over Tailscale reached `http://192.168.0.20` but `192.168.0.22:3001` failed with "cannot parse response".
**Cause:** Safari assumes `http://` when no scheme is typed; port 3001 only speaks TLS, so Safari got an encrypted reply to a plain-text request.
**Fix:** type `https://192.168.0.22:3001` in full, accept the self-signed certificate, bookmark it.
