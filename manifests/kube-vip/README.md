# kube-vip

`kube-vip.yaml` is **generated** on k3s-1 in [Phase 2, step 2.4](../../docs/02-k3s-ha.md#24-kube-vip-floating-api-ip) and lives on the node at
`/var/lib/rancher/k3s/server/manifests/kube-vip.yaml`.

Copy it here after generating it so the repo shows exactly what's running:

```bash
scp k3s-1:/var/lib/rancher/k3s/server/manifests/kube-vip.yaml manifests/kube-vip/
```

Settings used: ARP mode, control plane, VIP `192.168.0.10`, leader election.
