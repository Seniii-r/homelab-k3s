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

1. Write the Ubuntu Server 26.04 LTS ISO to a USB stick (Rufus or balenaEtcher).
2. Boot from USB (**F12** for the one-time boot menu).
3. Installer choices:
   - Installation type: **Ubuntu Server (minimized)**
   - Storage: **Use an entire disk** → on the summary screen, edit `ubuntu-lv` and set its size to the **max** (the default only uses half the volume group).
   - Hostname: `k3s-1`, `k3s-2`, or `k3s-3`
   - SSH: ✅ **Install OpenSSH server** → **Import SSH identity from GitHub** → your GitHub username
   - Featured snaps: **skip all**
4. Reboot and remove the USB.

Repeat on all three machines.

## 1.4 Laptop lid settings (k3s-2, k3s-3)

So the laptops keep running with the lid closed:

```bash
sudo sed -i 's/^#\?HandleLidSwitch=.*/HandleLidSwitch=ignore/' /etc/systemd/logind.conf
sudo sed -i 's/^#\?HandleLidSwitchExternalPower=.*/HandleLidSwitchExternalPower=ignore/' /etc/systemd/logind.conf
sudo systemctl restart systemd-logind
```

Check:

```bash
grep -E '^HandleLidSwitch' /etc/systemd/logind.conf
```

## 1.5 Basic hardening (all nodes)

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades
```

Turn off SSH password login:

```bash
echo -e "PasswordAuthentication no\nKbdInteractiveAuthentication no" | sudo tee /etc/ssh/sshd_config.d/99-keys-only.conf
sudo systemctl restart ssh
```

> ⚠️ Confirm key login works in a **second terminal** before closing the first.

## 1.6 DHCP reservations on the router

On the TP-Link: **Advanced → Network → DHCP Server → Address Reservation**.

| Device | MAC | IP |
|---|---|---|
| k3s-1 | `xx:xx:xx:xx:xx:xx` | 192.168.0.11 |
| k3s-2 (USB-C adapter MAC) | `xx:xx:xx:xx:xx:xx` | 192.168.0.12 |
| k3s-3 | `xx:xx:xx:xx:xx:xx` | 192.168.0.13 |

Get each MAC with `ip link`. For the 7340, use the **USB-C adapter's** MAC, not the Wi-Fi card. Reboot each node so it picks up its reserved IP.

Record disk size and type for each node here (Longhorn needs room for 2 copies):

| Node | Disk | Size |
|---|---|---|
| k3s-1 | | |
| k3s-2 | | |
| k3s-3 | | |

## 1.7 SSH config on your PC

`~/.ssh/config`:

```
Host k3s-1
  HostName 192.168.0.11
Host k3s-2
  HostName 192.168.0.12
Host k3s-3
  HostName 192.168.0.13
Host k3s-*
  User seni
```

## ✅ Done when

```bash
ssh k3s-1 hostname   # → k3s-1
ssh k3s-2 hostname   # → k3s-2
ssh k3s-3 hostname   # → k3s-3
```

All three work with keys and no password prompt.

## Notes / problems hit

<!-- Write anything that went wrong and how you fixed it. Move big ones to troubleshooting.md -->
