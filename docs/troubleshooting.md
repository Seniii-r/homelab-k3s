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
**Fix:** pin it with a HelmChartConfig on k3s-1 at `/var/lib/rancher/k3s/server/manifests/traefik-config.yaml`:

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
        metallb.universe.tf/loadBalancerIPs: 192.168.0.20
```

### Longhorn volumes stuck attaching on Ubuntu
**Cause:** `multipathd` claims the device.
**Fix:** blacklist in `/etc/multipath.conf` — see [Phase 4.1](04-storage.md#41-node-prerequisites-all-three-nodes).

### kube-vip not answering on one node
**Cause:** interface name differs (often the 7340's USB-C adapter).
**Fix:** see the note in [Phase 2.4](02-k3s-ha.md#24-kube-vip-floating-api-ip).

### Can't reach MetalLB IPs over Tailscale
**Check:** routes approved in the admin console; `ip_forward` enabled on the subnet routers.

---

## My entries

<!-- Add yours below -->
