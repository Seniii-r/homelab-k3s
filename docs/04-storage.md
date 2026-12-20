# Phase 4 — Storage (Longhorn)

**Goal:** replicated volumes (2 copies) so a pod that moves nodes keeps its data.
**Needs:** Phase 3 done, Helm on your PC.
**Time:** ~1 hour.

← [Phase 3](03-networking.md) · Next: [Phase 5 →](05-workloads.md)

---

## 4.1 Node prerequisites (all three nodes)

`open-iscsi`, `nfs-common` and `cryptsetup` were installed in Phase 1.

```bash
apt policy open-iscsi                      # avoid 2.1.12 (breaks Longhorn attach)
sudo systemctl enable --now iscsid         # iscsid, NOT open-iscsi.service
systemctl is-active iscsid                 # active

printf 'iscsi_tcp\ndm_crypt\nnfs\n' | sudo tee /etc/modules-load.d/longhorn.conf
sudo modprobe -a iscsi_tcp dm_crypt nfs
lsmod | grep -E '^(iscsi_tcp|dm_crypt|nfs) '

sudo systemctl disable --now multipathd.socket multipathd
systemctl is-active multipathd multipathd.socket     # inactive, inactive
```

multipathd grabs Longhorn's `/dev/sdX` devices and breaks mounts; the nodes have no SAN, so it's turned off entirely. Disable the socket too, or socket activation brings it back.

CoreDNS to 2 replicas (one replica = cluster DNS outage if its node dies):

```powershell
kubectl -n kube-system scale deployment coredns --replicas=2
kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide     # on different nodes
```

## 4.2 Preflight check (on k3s-1)

```bash
export LHVERSION=v1.13.0
curl -sSfL -o longhornctl https://github.com/longhorn/cli/releases/download/${LHVERSION}/longhornctl-linux-amd64
chmod +x longhornctl
sudo k3s kubectl create namespace longhorn-system     # checker runs in this namespace
sudo KUBECONFIG=/etc/rancher/k3s/k3s.yaml ./longhornctl check preflight
rm longhornctl
```

Target: no `error:` or `warn:` on any node.

## 4.3 Install Longhorn (Helm)

```powershell
winget install Helm.Helm
helm repo add longhorn https://charts.longhorn.io
helm repo update
helm install longhorn longhorn/longhorn --namespace longhorn-system --version 1.13.0 -f manifests/longhorn/values.yaml
kubectl -n longhorn-system get pods -w      # 2–5 min until all Running
```

[`manifests/longhorn/values.yaml`](../manifests/longhorn/values.yaml): 2 replicas, and force-delete pods on dead nodes so RWO volumes can move ([decision 012](decisions.md)). Changing values later:

```powershell
helm upgrade longhorn longhorn/longhorn -n longhorn-system --version 1.13.0 -f manifests/longhorn/values.yaml
```

Confirm in the UI: Settings → General → "Pod Deletion Policy When Node is Down".

## 4.4 Longhorn is the only default StorageClass

On k3s-1 (bash quotes the JSON reliably):

```bash
sudo kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
sudo kubectl get storageclass      # only longhorn says (default)
```

## 4.5 Longhorn UI

The UI has no login, so it never gets a MetalLB IP:

```powershell
kubectl -n longhorn-system port-forward svc/longhorn-frontend 8080:80
# http://localhost:8080
```

## 4.6 Failover test

[`manifests/longhorn/test-volume.yaml`](../manifests/longhorn/test-volume.yaml): a PVC (no storageClassName, so it also proves the default) and a Deployment (a bare Pod would not be recreated elsewhere).

```powershell
kubectl apply -f manifests/longhorn/test-volume.yaml
kubectl get pvc lh-test                                   # Bound, longhorn
kubectl get pods -l app=lh-test -o wide                   # note the node
kubectl exec deploy/lh-test -- sh -c 'date > /data/proof.txt; echo written-before-failover >> /data/proof.txt'
```

Power off that node, then watch: `kubectl get pods -l app=lh-test -o wide -w`. Expect ~6–7 min (1 min to NotReady, 5 min eviction, then Longhorn force-deletes and the volume attaches on a healthy node).

```powershell
kubectl exec deploy/lh-test -- cat /data/proof.txt
```

## ✅ Done when

`proof.txt` is readable from a pod on a different node after its original node was powered off. Clean up:

```powershell
kubectl delete -f manifests/longhorn/test-volume.yaml
```

## Notes / problems hit

### 2026-12-15: Node prep done, preflight clean

- All nodes: iscsid enabled + running, multipathd + socket disabled, modules `iscsi_tcp dm_crypt nfs` loaded at boot.
- open-iscsi 2.1.11 on 26.04.
- CoreDNS scaled to 2 replicas.
- `longhornctl v1.13.0 check preflight`: no errors/warnings on k3s-1/2/3.
- Hit on the way: enabled `open-iscsi.service` instead of `iscsid`, `nfs` module missing, preflight needing the namespace, misspelled `LHVERSION`. See [troubleshooting](troubleshooting.md#my-entries).

### 2026-12-20: Longhorn live, failover test passed ✅ Phase 4 complete

- Longhorn 1.13.0 via Helm: 2 replicas, node-down pod deletion policy set.
- `local-path` un-defaulted; `longhorn` is the only default StorageClass.
- 885 Gi schedulable across 3 nodes (278 Gi reserved by Longhorn).
- Test pod's original node powered off; pod rescheduled to k3s-2, data intact:

```
$ kubectl get pods -l app=lh-test -o wide
NAME                       READY   STATUS    RESTARTS   AGE   IP           NODE
lh-test-7886cdbb44-wchb5   1/1     Running   0          21m   10.42.1.69   k3s-2

$ kubectl exec deploy/lh-test -- cat /data/proof.txt
Wed Dec 16 04:41:25 UTC 2026
written-before-failover
```

Test resources deleted; `test-volume.yaml` kept for re-runs after upgrades.
