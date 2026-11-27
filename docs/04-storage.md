# Phase 4 — Storage (Longhorn)

**Goal:** replicated volumes (2 copies) so a pod that moves nodes keeps its data.
**Needs:** Phase 3 done.
**Time:** ~45 min.

← [Phase 3](03-networking.md) · Next: [Phase 5 →](05-workloads.md)

---

## 4.1 Node prerequisites (all three nodes)

```bash
sudo apt install -y open-iscsi nfs-common
sudo systemctl enable --now iscsid
```

Ubuntu's `multipathd` can grab Longhorn's devices and break mounts. Blacklist standard disks:

```bash
cat <<'EOF' | sudo tee -a /etc/multipath.conf
blacklist {
    devnode "^sd[a-z0-9]+"
}
EOF
sudo systemctl restart multipathd
```

(Or remove it entirely if nothing else uses it: `sudo apt purge multipath-tools`.)

## 4.2 Install Longhorn

```bash
helm repo add longhorn https://charts.longhorn.io
helm repo update
helm install longhorn longhorn/longhorn \
  --namespace longhorn-system --create-namespace \
  --set persistence.defaultClassReplicaCount=2
kubectl -n longhorn-system get pods -w   # wait until all Running
```

## 4.3 Make Longhorn the default StorageClass

k3s ships `local-path` as the default. Two defaults cause surprises, so switch it:

```bash
kubectl patch storageclass local-path \
  -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
kubectl get storageclass   # only longhorn should say (default)
```

## 4.4 Longhorn UI (optional)

Keep it internal and reach it with a port-forward:

```bash
kubectl -n longhorn-system port-forward svc/longhorn-frontend 8080:80
# open http://localhost:8080
```

## 4.5 Failover test

Apply [`manifests/longhorn/test-volume.yaml`](../manifests/longhorn/test-volume.yaml):

```bash
kubectl apply -f manifests/longhorn/test-volume.yaml
kubectl exec vol-test -- sh -c 'echo "survived $(date)" > /data/proof.txt'
kubectl get pod vol-test -o wide     # note which node it's on
```

Power that node off. Delete the stuck pod and recreate it:

```bash
kubectl delete pod vol-test --force --grace-period=0
kubectl apply -f manifests/longhorn/test-volume.yaml
kubectl exec vol-test -- cat /data/proof.txt
```

## ✅ Done when

`proof.txt` is readable after its original node was powered off. Clean up:

```bash
kubectl delete -f manifests/longhorn/test-volume.yaml
```

## Notes / problems hit

<!-- -->
