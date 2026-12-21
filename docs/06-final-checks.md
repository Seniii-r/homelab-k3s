# Phase 6 — Final checks

**Goal:** prove the cluster survives losing its busiest node, have restore points and credentials saved, and patch the OS without downtime.
**Needs:** Phases 1–5 done.
**Time:** ~1 hour.

← [Phase 5](05-workloads.md) · [README](../README.md)

---

## 6.1 etcd snapshots

etcd holds the whole cluster state. k3s snapshots it automatically (every 12 h, keeps 5) on each server node, in `/var/lib/rancher/k3s/server/db/snapshots/`. A snapshot is only taken while k3s is running on that node.

```bash
sudo k3s etcd-snapshot ls                     # list
sudo k3s etcd-snapshot save --name pre-drill  # manual restore point before risky work
```

The `Unknown flag --cluster-init found in config.yaml, skipping` warnings are harmless: the snapshot subcommand reads the server config but only uses snapshot settings.

Not covered yet: snapshots live on the nodes themselves. Copying them off-site (k3s supports S3-compatible targets) is a later improvement.

## 6.2 Credentials in the password manager

- [ ] k3s cluster token
- [ ] kubeconfig (`$HOME\.kube\config`), as a secure attachment
- [ ] SSH key `For_kube_laptops` + passphrase
- [ ] GitHub key `github_homelab` + passphrase
- [ ] Kali desktop username + password

## 6.3 Failure drill (pull the busiest node)

Start everything (`gui up`, `lab up` on the devbox), record where pods run and who holds the VIP, then power off the node carrying the most workloads:

```powershell
kubectl get pods -A -o wide | Select-String "devbox|desktop|dvwa|juice|webgoat"
kubectl -n kube-system get lease plndr-cp-lock -o jsonpath="{.spec.holderIdentity}"
```

```bash
sudo poweroff     # on that node
```

Watch and check from the PC:

```powershell
kubectl get pods -A -o wide -w | Select-String "devbox|dvwa|desktop"
kubectl get nodes
ssh devbox "hostname; cat ~/persist-test.txt"   # new pod name, same file
```

Expect ~6–10 min for the devbox: ~1 min to `NotReady`, 5 min before eviction, then Longhorn force-deletes the old pod and attaches the volume on a healthy node. The Kali desktop stays `Pending` until its pinned node (k3s-2) returns. Power the node back on; all nodes `Ready`, Longhorn volumes back to `healthy`.

## 6.4 Rolling OS updates (one node at a time)

Before **each** node, every Longhorn volume must be healthy (both replicas present):

```powershell
kubectl -n longhorn-system get volumes.longhorn.io    # ROBUSTNESS: healthy
```

1. Drain (from the PC): `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`
2. On the node: `sudo apt update`, check `apt policy open-iscsi` (Candidate must not be `2.1.12`), then `sudo apt full-upgrade -y && sudo reboot`
3. When it's back: `kubectl uncordon <node>`; `kubectl get nodes` shows `Ready` without `SchedulingDisabled`
4. Wait for Longhorn `healthy`, then the next node. Order: k3s-3, k3s-1, k3s-2.

## ✅ Done when

1. A pre-drill etcd snapshot exists.
2. Credentials are in the password manager.
3. With the busiest node off: API answers, devbox comes back elsewhere with its files, lab targets reschedule.
4. All three nodes patched and back in service, volumes healthy.

## Notes / problems hit

### 2026-12-20: etcd snapshots

```
$ sudo k3s etcd-snapshot ls     (k3s-1)
etcd-snapshot-k3s-1-1796212804   14614560   2026-12-02T12:00:04Z
etcd-snapshot-k3s-1-1796256005   14614560   2026-12-03T00:00:05Z
etcd-snapshot-k3s-1-1797292804   14614560   2026-12-15T00:00:04Z
etcd-snapshot-k3s-1-1797379200   14614560   2026-12-16T00:00:00Z
etcd-snapshot-k3s-1-1797552005   16707616   2026-12-18T00:00:05Z
pre-drill-k3s-1-1797810920       18399264   2026-12-20T23:55:20Z
```

Gaps in the dates match times k3s-1 was powered off (between sessions, during tests).

### 2026-12-20: Failure drill passed ✅

Before: devbox, desktop, DVWA, Juice Shop and WebGoat all on **k3s-2** (the 16 GB node, so the scheduler favoured it); VIP on k3s-3. Powered off k3s-2.

| Check | Result |
|---|---|
| API | Kept answering; k3s-2 `NotReady`, VIP stayed on k3s-3 |
| devbox | New pod `devbox-…-pmgtt` on **k3s-3**; `cat ~/persist-test.txt` → `survived` |
| DVWA | Recreated on k3s-3 (`dvwa-…-ktp6q`, Running) |
| Kali desktop | New pod `Pending` until k3s-2 returned (pinned, by design), then Running on k3s-2 |
| After power-on | All 3 nodes `Ready`; devbox stayed on k3s-3 (Kubernetes doesn't move healthy pods back) |

The first replacement devbox (`-w7cgr`) started while the volume was still moving and was deleted by Longhorn (auto-delete pod when its volume detaches unexpectedly); the second (`-pmgtt`) came up clean. Self-healing, not a failure.

### 2026-12-20: Remote access from the phone

Phone on cellular + Tailscale reached Traefik (`http://192.168.0.20`) and the Kali desktop (`https://192.168.0.22:3001`). Safari first failed with "cannot parse response" because it defaulted to `http://` on an HTTPS-only port ([troubleshooting](troubleshooting.md#iphone-safari-cannot-parse-response-on-the-kali-desktop)).
