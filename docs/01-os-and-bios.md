# Phase 1 — OS and BIOS

**Goal:** three machines running Ubuntu Server 26.04, reachable by SSH key at fixed IPs.
**Needs:** the three machines, a USB stick, the router admin page.
**Time:** ~1–2 hours.

← [README](../README.md) · Next: [Phase 2 →](02-k3s-ha.md)

---

## 1.1 Confirm the subnet first

Boot any machine (or use your PC on the same LAN) and run:

```bash
ip a
```

If your address isn't `192.168.0.x`, shift every address in the [network plan](../README.md#network-plan) before going further.

## 1.2 BIOS settings

Enter BIOS with **F2** at the Dell logo.

| Machine | Setting | Value |
|---|---|---|
| Laptops (7340, 5410) | Power → Battery Charge Configuration | **Primarily AC Use** |
| Laptops | Power → Wake on AC | **Enabled** |
| OptiPlex 5050 | Power Management → AC Recovery | **Power On** |
| All | Storage | Confirm the boot disk is an **SSD** (etcd writes constantly) |

> 📸 Screenshot each changed BIOS page and drop it in `docs/images/` — BIOS menus are easy to forget.

## 1.3 Install Ubuntu Server 26.04

1. Write the Ubuntu Server 26.04.1 LTS ISO to a USB stick (Rufus or balenaEtcher).
2. Boot from USB (**F12** for the one-time boot menu).
3. Installer choices:
   - Installation type: **Ubuntu Server (minimized)**
   - Storage: **Use an entire disk** → on the summary screen, edit `ubuntu-lv` and set its size to the **max** (the default only uses 100G).
   - Hostname: `k3s-1`, `k3s-2`, or `k3s-3`
   - SSH: ✅ **Install OpenSSH server**
   - Featured snaps: **skip all**
4. Reboot and remove the USB.

If you forgot to grow the LV, fix it live (safe on a mounted root):

```bash
sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
df -h /
```

Confirm every boot disk is an SSD (`0` = SSD):

```bash
lsblk -d -o name,rota
```

## 1.4 DHCP reservations on the router

On the TP-Link: **Advanced → Network → DHCP Server → Address Reservation**.

| Device | MAC | IP |
|---|---|---|
| k3s-1 | `xx:xx:xx:xx:xx:xx` | 192.168.0.11 |
| k3s-2 (USB-C adapter MAC) | `xx:xx:xx:xx:xx:xx` | 192.168.0.12 |
| k3s-3 | `xx:xx:xx:xx:xx:xx` | 192.168.0.13 |

Get each MAC with `ip link`. For the 7340, use the **USB-C adapter's** MAC, not the Wi-Fi card. Reboot each node and check with `ip -br a`.

| Node | Disk | Size |
|---|---|---|
| k3s-1 | SATA SSD (`sda`) | 238.5 GB |
| k3s-2 | NVMe SSD | 476.9 GB |
| k3s-3 | NVMe SSD | 238.5 GB |

## 1.5 Rename the NIC to `lan0` (all nodes)

The wired NIC has a different name on each machine (`enp0s31f6`, `enp0s13f0u2`, `eno2`), and the 7340's USB name changes if the adapter moves ports. kube-vip, flannel and MetalLB all get one config, so every node uses the same name. Do **one node first** — a mistake means plugging in a monitor.

```bash
ls /etc/netplan/                                   # usually 00-installer-config.yaml
ls /etc/cloud/cloud.cfg.d/                         # if 00-subiquity-disable-cloudinit-networking.cfg exists, skip the next line
echo 'network: {config: disabled}' | sudo tee /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
sudo mv /etc/netplan/00-installer-config.yaml ~/netplan-backup.yaml
sudo nano /etc/netplan/01-lan0.yaml
```

```yaml
network:
  version: 2
  ethernets:
    lan0:
      match:
        macaddress: "xx:xx:xx:xx:xx:xx"   # this node's wired MAC
      set-name: lan0
      dhcp4: true
```

```bash
sudo chmod 600 /etc/netplan/01-lan0.yaml
sudo netplan generate        # no output = valid
sudo reboot
ip -br a                     # lan0  UP  192.168.0.1x/24
```

See [`manifests/netplan/01-lan0.example.yaml`](../manifests/netplan/01-lan0.example.yaml).

## 1.6 SSH keys and hardening (all nodes)

Generate a key on the PC (with a passphrase) and keep it in `~/.ssh`, never in a project folder:

```powershell
ssh-keygen -t ed25519 -f $HOME\.ssh\For_kube_laptops
```

Append the `.pub` line to `~/.ssh/authorized_keys` on each node, then fix permissions (sshd ignores loose ones):

```bash
chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys
```

`~/.ssh/config` on the PC:

```
Host k3s-*
    User seni
    IdentityFile ~/.ssh/For_kube_laptops
    IdentitiesOnly yes

Host k3s-1
    HostName 192.168.0.11
Host k3s-2
    HostName 192.168.0.12
Host k3s-3
    HostName 192.168.0.13
```

Load the key into ssh-agent once (Admin PowerShell for the service):

```powershell
Get-Service ssh-agent | Set-Service -StartupType Automatic
Start-Service ssh-agent
ssh-add $HOME\.ssh\For_kube_laptops
ssh -o PasswordAuthentication=no k3s-1 hostname   # must print k3s-1 before going further
```

Turn off password login (`00-` so it wins over any `50-cloud-init.conf`: sshd uses the first value it reads):

```bash
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' | sudo tee /etc/ssh/sshd_config.d/00-hardening.conf
sudo sshd -t
sudo systemctl reload ssh
sudo sshd -T | grep -iE 'passwordauth|kbdinteractive'    # both "no"
```

> ⚠️ Confirm key login works in a **second terminal** before closing the first.

Packages needed later (Longhorn) plus security updates:

```bash
sudo apt update && sudo apt install -y unattended-upgrades open-iscsi nfs-common cryptsetup
```

## 1.7 Laptop lid settings (k3s-2, k3s-3)

```bash
sudo mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\nHandleLidSwitchDocked=ignore\n' | sudo tee /etc/systemd/logind.conf.d/lid.conf
sudo systemctl restart systemd-logind
systemd-analyze cat-config systemd/logind.conf | grep -i lid
```

Test: `ping 192.168.0.12 -t` from the PC, close the lid, replies keep coming.

## ✅ Done when

```bash
ssh k3s-1 hostname   # → k3s-1
ssh k3s-2 hostname   # → k3s-2
ssh k3s-3 hostname   # → k3s-3
```

All three work with keys and no password prompt, on `lan0` at .11/.12/.13.

## Notes / problems hit

### 2026-11-26/27: Phase 1 complete ✅

- Subnet confirmed as `192.168.0.x`; plan unchanged.
- `ubuntu-lv` was left at 100G on all three nodes → grown live with `lvextend -r` (k3s-1 232G, k3s-2 466G, k3s-3 232G).
- All boot disks confirmed SSD (`rota 0`).
- Netplan file was `00-installer-config.yaml`, and cloud-init networking was already disabled by the installer.
- NICs renamed to `lan0` on all three; reservations .11/.12/.13 applied.
- `authorized_keys` was **empty** after install (GitHub key import never happened), so a new ed25519 key was generated and added by hand before passwords were turned off.
- Lid-close tested on both laptops: no dropped pings.

See [troubleshooting](troubleshooting.md#my-entries).
