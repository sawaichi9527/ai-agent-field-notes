# Playbook 0052 — A live X cursor on a black screen means the session never painted

**Applies to:** desktop Linux with a compositor window manager (GNOME/mutter here; the Wayland
analogue is the same argument) on VMs and bare metal, especially GDM autologin / the first login
after boot.
**Answers:** "The graphical target came up but the screen is black with a pointer. Did the GPU/X
crash, or is the session alive and just never painted?"

This is the method behind
[`cases/2026-12-26-ubuntu-2404-black-screen-x-cursor-mutter-stage-update/`](../cases/2026-12-26-ubuntu-2404-black-screen-x-cursor-mutter-stage-update/).

## The rule

**The cursor is a different drawing path from the desktop.** On X11 the pointer is a hardware/DRM
cursor plane updated by the X server; the desktop is drawn by the compositor's stage. A moving X
cursor therefore proves *X is up* (and often that the compositor process is alive), **not** that the
desktop was ever presented. A "black screen with an X cursor" is usually a session that reached
`GNOME Shell started` and then failed to repaint — not a GPU crash.

## Classify by what is still alive

| Observation | What it points at |
|---|---|
| Pointer moves, root `X` cursor, no desktop | X server up; compositor/UI not painted (this playbook) |
| Screen fully black, no pointer | display / DPMS / KMS / console-layer problem, not this |
| Pointer frozen but desktop visible | input stack / event loop, not paint |
| tty3 (Ctrl+Alt+F3) works | kernel + init + getty are fine; failure is above them |
| `gnome-shell` started once, then silent | process launched, painting is a separate question |
| `X connection to :0 broken` only at shutdown | X stayed alive the whole time (rules out an X crash) |

## The questions, in order

1. **Read the session lifecycle in the failed boot.**

   ```bash
   journalctl -b -1 -o short-iso --no-pager | grep -E \
     'gdm-autologin|New session|Running GNOME Shell|GNOME Shell started|Registering session|getty@tty3|login\[|shutdown|reboot|poweroff'
   ```

   A healthy GNOME startup has `Running GNOME Shell` → `GNOME Shell started` → `Registering session
   with GDM`, then UI work (DING, app startup). If those lines appear and then the log goes quiet
   until the VT switch, suspect "alive but not painting".

2. **Look for what is *absent*, not only for errors.**
   No coredump, no shell restart, no second `Running GNOME Shell`, no `X connection to :0 broken`
   before shutdown, no OOM. A silent stall is a legitimate failure mode; do not require an error to
   conclude one.

3. **Diff the failed boot's Xorg log against a healthy boot's.**
   Strip timestamps/PIDs/loader magic and diff `Xorg.0.log.old` (failed) vs `Xorg.0.log` (working).
   If they are identical apart from the shutdown tail, the X server / DDX is not the discriminator.
   Count the scary-sounding warnings across healthy boots too (`No surface to present from.`,
   `open /dev/fb0: Permission denied`, DRI3 / Gallium3D) — anything present in every boot cannot be
   the cause of the one that failed.

4. **Identify the recovery path.** `getty@tty3` + tty login + `shutdown`/`reboot` (or `Super+L`,
   or `systemctl restart gdm3`) tells you the user hit a frozen desktop, not a boot failure. It also
   dates the failure precisely.

5. **Match the compositor version to the upstream bug state.**
   `mutter` / `gnome-shell` version + session type (X11 vs Wayland) + kernel/GPU driver, then compare
   with Launchpad/upstream. "Latest in the archive" is not "fixed" — check the bug's SRU status,
   proposed, and any test PPA. For LP #2089709: mutter `46.2-1ubuntu0.24.04.18` was unpatched; the fix
   was `.20`/`.21` and only in a test PPA at the time.

6. **Prefer a cheaper workaround than a reboot.**
   `Super+L` → log in again, or `systemctl restart gdm3` from a tty. A reboot may "fix" it by winning
   the race and hides that the bug is still installed.

7. **Reduce the trigger while the fix is pending.**
   In the known mutter race, pointer movement during the login/session handover raises the failure
   rate; leave the mouse alone until the desktop paints.

## Anti-patterns

- ❌ blaming the GPU because `No surface to present from.` / `mob memory overflow` / DRI3 warnings
  appear — check the healthy boots first.
- ❌ interpreting "no errors in the log" as "nothing failed" — this failure is silent.
- ❌ treating a reboot that worked as proof the reboot fixed the cause — it only won the race.
- ❌ calling a silent stall a "crash" when there is no coredump, no restart, and the process is the
  same one throughout.

## Worked example (2026-12-26)

Ubuntu 24.04.5 VM, mutter 46.2-1ubuntu0.24.04.18, X11: after a warm reboot, autologin started, shell
reached `GNOME Shell started` + `Registering session with GDM`, then nothing for ~11.5 min; screen
black with a live X cursor; tty3 worked; `shutdown -h now` + cold power-on worked. Xorg logs of the
failed and healthy boots were identical; no crash/OOM/restart. LP #2089709's stage
`update_scheduled` leak matched the signature and the installed `.18`. See the case for the full
evidence and the fix/workaround.
