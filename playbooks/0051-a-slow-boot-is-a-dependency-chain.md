# Playbook 0051 — A slow boot is a dependency chain, not a slow unit

**Applies to:** systemd Linux hosts where `systemd-analyze` reports a long userspace time and
`systemd-analyze blame` shows one unit at the top (often a `wait-online`, a mount, or a `.service`
that is **failed after a timeout** rather than slow).
**Answers:** which unit actually owns the wall-clock delay, whether its job is meaningful on this
host, and how to make the fix survive image re-provisioning / re-enabling.

This is the method behind
[`cases/2026-12-26-ubuntu-slow-boot-networkd-wait-online/`](../cases/2026-12-26-ubuntu-slow-boot-networkd-wait-online/).

## The rule

**`blame` is a leaderboard; `critical-chain` is the dependency graph.** A unit can be fast to start
and still own two minutes of wall clock because it waits for a timeout and blocks a target that
GDM/multi-user needs. Read the chain from `graphical.target` down to the unit that is *blocking*,
not just the first line of `blame`.

## The questions, in order

1. **What is the critical chain?**

   ```bash
   systemd-analyze
   systemd-analyze blame | head -20
   systemd-analyze critical-chain --fuzz=0
   systemd-analyze critical-chain network-online.target
   ```

   If `critical-chain` stops at a target (e.g. `remote-fs-pre.target`) without showing the slow
   unit, look at that target's `After=`/`Before=` (below): its dependencies inherit the delay.

2. **Is the top unit slow, or failed after a timeout?**

   ```bash
   journalctl -b -u <unit> --no-pager | tail
   systemctl list-units --failed --no-pager
   ```

   Here: `systemd-networkd-wait-online` waited its default 2 min and exited 1 — not a slow start.

3. **Is the unit's job meaningful on this host?** A wait-online for a network manager that does
   not manage any link is a pure tax. Compare the real owner:

   ```bash
   nmcli -t device status          # NetworkManager view
   networkctl list                 # networkd view — "unmanaged" here
   systemctl is-enabled NetworkManager-wait-online.service systemd-networkd-wait-online.service
   ```

4. **What pulled it in, and will it come back?**

   ```bash
   ls -la /etc/systemd/system/*.target.wants/*wait-online*
   systemctl show network-online.target -p After
   ```

   Image-shipped symlinks (cloud images often enable both wait-online units) survive
   provisioning. `disable` removes the symlink; `mask` stops someone from re-enabling it.

5. **One-off or every boot?**

   ```bash
   journalctl --list-boots
   journalctl -b -1 -u <unit> --no-pager | tail
   ```

6. **Verify without rebooting** (boot time only shows on the next boot, but the fix is checkable):

   ```bash
   systemctl is-enabled <unit>                     # masked/disabled
   ls /etc/systemd/system/network-online.target.wants/
   systemctl list-dependencies network-online.target
   ```

   The failed state of the current boot's unit stays until reboot — that is expected.

7. **Only then trim parallel seconds.** After the chain blocker is gone, remaining units are
   second-scale and parallel; savings are not additive. Disable only what is unused on this host,
   and remember a socket-triggered service needs its socket disabled/stopped too.

## Worked example (2026-12-26)

Ubuntu 24.04.5 VM: `systemd-analyze` = kernel 9.691 s + userspace 2 min 6.339 s.
`blame` top = `systemd-networkd-wait-online.service` 2 min 166 ms (failed); NetworkManager owns
`ens33` (`netplan-ens33`), networkd sees both links `unmanaged`; the cloud image's
`network-online.target.wants/systemd-networkd-wait-online.service` symlink was still enabled and
`NetworkManager-wait-online` finished in 195 ms. Chain: networkd-wait-online → network-online.target
→ iscsid/open-iscsi → remote-fs-pre → remote-fs → apport → multi-user → graphical → gdm.
Fix: `disable` + `mask` networkd-wait-online, keep NM-wait-online. Expected 15–20 s next boot.

## Two no-op traps

- **`disable` does not stop a running unit.** Use `disable --now`; otherwise it keeps running
  until reboot (and for `systemd-networkd-wait-online` the current boot's failed state remains).
- **A socket keeps triggering a disabled service.** `systemctl disable avahi-daemon.service` while
  `avahi-daemon.socket` is active warns "its triggering units are still active" — disable/stop the
  socket too (same for `multipathd.service` + `multipathd.socket`).
