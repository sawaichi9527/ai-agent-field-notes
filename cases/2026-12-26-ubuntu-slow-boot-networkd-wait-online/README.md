# Case: Ubuntu boots in 2 min 16 s — `systemd-networkd-wait-online` times out while NetworkManager owns the network

**Tool:** Ubuntu 24.04.5 LTS (GNOME 46, X11, kernel 7.0.0-56), systemd, NetworkManager + systemd-networkd,
cloud image (`/etc/netplan/50-cloud-init.yaml`) · **Date:** 2026-12-26
**Full write-up:** [`write-up.md`](write-up.md) (Chinese — boot-log evidence, exact commands, verification)
**Playbook:** [`playbooks/0051-a-slow-boot-is-a-dependency-chain.md`](../../playbooks/0051-a-slow-boot-is-a-dependency-chain.md)

## Symptom

`systemd-analyze` reports **9.691 s kernel + 2 min 6.339 s userspace = 2 min 16.030 s**. The graphical
target waits ~2 minutes before GDM appears. `systemd-analyze blame` names one unit:

```
2min 166ms systemd-networkd-wait-online.service
```

It is not a slowly-starting unit — it is **failing after a 2-minute timeout**:

```
systemd-networkd-wait-online[980]: Timeout occurred while waiting for network connectivity.
systemd[1]: systemd-networkd-wait-online.service: Main process exited, code=exited, status=1/FAILURE
systemd[1]: Failed to start systemd-networkd-wait-online.service
```

The network is fine: `nmcli device status` → `ens33:ethernet:connected:netplan-ens33`;
`networkctl list` → ens33 and lo are **unmanaged** by networkd. `NetworkManager-wait-online.service`
finishes in 195 ms. The previous boot (`-1`) shows the same failure — it is every boot, not a one-off.

## Root cause

The cloud image left `/etc/systemd/system/network-online.target.wants/systemd-networkd-wait-online.service`
enabled (symlink dated before the VM was provisioned). On this host the netplan renderer is
NetworkManager, so networkd has no managed links; networkd's wait-online still waits its default
2 minutes for "network to be configured" and then exits 1. Everything ordered after
`network-online.target` inherits the delay, including the boot critical chain:

```
systemd-networkd-wait-online (timeout) → network-online.target
  → iscsid/open-iscsi → remote-fs-pre.target → remote-fs.target
  → apport.service → multi-user.target → graphical.target → gdm
```

## Fix

```bash
systemctl disable systemd-networkd-wait-online.service
systemctl mask systemd-networkd-wait-online.service
```

`NetworkManager-wait-online.service` stays enabled (195 ms, keeps the "network is online" ordering
meaning). Verification without rebooting:

```
$ systemctl is-enabled systemd-networkd-wait-online.service
masked
$ ls /etc/systemd/system/network-online.target.wants/
NetworkManager-wait-online.service
$ systemctl list-dependencies network-online.target
network-online.target
└─NetworkManager-wait-online.service
```

Expected effect: next boot ≈ kernel 9.7 s + userspace ~6–10 s → **15–20 s total**. The current boot's
failed unit stays in `systemctl --failed` until reboot. Rollback:
`sudo systemctl unmask systemd-networkd-wait-online.service && sudo systemctl enable systemd-networkd-wait-online.service`.

## Optional trimming (same session)

After the fix, remaining units are second-scale and run in parallel; the following were disabled on
this VM (all re-enablable with `systemctl enable --now <unit>`):

| Unit | Boot cost | Why it is optional here |
|---|---|---|
| `gnome-remote-desktop.service` | 1.57 s | remote desktop not used; `disable` only, not stopped (avoids cutting an active remote session) |
| `gpu-manager.service` | 1.31 s | no proprietary GPU switching on this VM |
| `power-profiles-daemon.service` | 1.23 s | desktop power profiles irrelevant in a VM |
| `avahi-daemon.{service,socket}` | 1.22 s | mDNS discovery not needed |
| `multipathd.{service,socket}` | 474 ms | single-disk VM, no multipath storage (also silences `sda: failed to get sysfs uid` udev noise) |
| `apport.service` | 327 ms | crash-report uploader not needed |

**Savings are not additive** (most of these run in parallel). The kernel 9.7 s is VM boot speed; no
large tunable remains there.

## Non-blocking log noise (left alone)

- `gkr-pam: couldn't unlock the login keyring`, `app-gnome-gnome-keyring-secrets-*.scope` and
  `user-dirs-update-gtk` scope failures — autologin keyring/session race, not boot time.
- kernel: `piix4_smbus ... SMBus base address uninitialized`, `No TPM device found`,
  `drm_fb_helper_damage_work hogged CPU` — VM/BIOS facts.

## Follow-up: apt-daily still invoked wait-online

Even after the unit is disabled, `apt-daily.service` / `apt-daily-upgrade.service` run
`ExecStartPre=-/usr/lib/apt/apt-helper wait-online`, which executes
`/lib/systemd/systemd-networkd-wait-online` **directly** (not through the masked unit). Because
`systemd-networkd` is active while managing nothing, apt-helper picks it and each timer run pays a
30 s timeout — seen twice in boot -2 (08:43:24 and 12:02:53), with APT itself succeeding. Fix:
drop-ins clearing `ExecStartPre=` in both apt-daily units (`systemctl show apt-daily.service -p
ExecStartPre` → empty); see write-up §7. The unit is also now `mask`ed on this VM (it had only been
`disabled`). `disable`/`mask` does not stop a helper that the caller executes directly.

## Transferable lessons

| Lesson | Why it generalises |
|---|---|
| **A slow boot is a dependency chain, not a slow unit** — `blame` is a leaderboard; `critical-chain` names the blocker | here the unit was fast to start and failed after a timeout; the *target* it blocks makes GDM wait |
| **A failed wait-online can dominate while the network works** | verify the real network owner first (`nmcli device status` vs `networkctl list`); a unit for an unused manager is a pure 2-minute tax |
| **Image-shipped symlinks survive provisioning** | check `/etc/systemd/system/*.target.wants/*`; `mask` prevents cloud-init/netplan from re-enabling what `disable` removed |
| **Compare previous boots** (`journalctl -b -1`) before believing a one-off | the same timeout was in boot -1; the fix is systemic, not a coincidence |
| **`disable` does not stop a running unit / socket-triggered unit** | use `disable --now`; disabling a service whose socket still triggers it warns "triggering units still active" — disable/stop the socket too |

Related boot cases with a different mechanism:
[`2026-11-20-grace-c1-kernel-undo-switch/`](../2026-11-20-grace-c1-kernel-undo-switch/) (GRUB kernel pointer)
and [`2026-11-25-nuc6-alc283-cold-boot-not-reboot/`](../2026-11-25-nuc6-alc283-cold-boot-not-reboot/) (cold boot / AC rail).
No existing repo case covered `systemd-analyze` boot-time analysis — this is the first.
