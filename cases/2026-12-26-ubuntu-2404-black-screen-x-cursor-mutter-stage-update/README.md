# Case: Ubuntu 24.04 boots to a black screen with only an X cursor — the session starts, mutter never paints

**Tool:** Ubuntu 24.04.5 LTS VM, GNOME 46 / gnome-shell 46.0, mutter 46.2-1ubuntu0.24.04.18, X11, kernel 7.0.0-56-generic, VMware SVGA II (vmwgfx, no DRI3 → llvmpipe) · **Date:** 2026-12-26
**Full write-up:** [`write-up.md`](write-up.md) (Chinese — boot timeline, evidence, ruled-out causes, package state, commands)
**Playbook:** [`playbooks/0052-a-live-x-cursor-means-the-session-never-painted.md`](../../playbooks/0052-a-live-x-cursor-means-the-session-never-painted.md)

## Symptom

After a warm reboot (the previous session ended with a normal GNOME "Restart"), GDM autologin starts the X11 session and the screen stays **black with only the X cursor**. The pointer moves; the desktop never appears. No dialog, no console text. `Ctrl+Alt+F3` gives a working tty3; after `sudo shutdown -h now` and a cold power-on the next boot works. The failed boot had been up ~12 minutes before the VT switch. The previous boot was healthy, and the same machine had rebooted cleanly several times that day — this is intermittent.

## Root cause

Known mutter race: [LP #2089709](https://bugs.launchpad.net/ubuntu/+source/mutter/+bug/2089709) ("Ubuntu 24.04 sometimes logs in to a black screen if the mouse is moved during login"). Upstream fix: mutter commit `24083e1e` — *stage: Clear update_scheduled field when update discarded* (MR !4152), shipped in mutter 47.3 / 48.0+, backported to noble as `46.2-1ubuntu0.24.04.20` / `.21`.

`handle_frame_clock_frame()`'s early-discard path (stage not realized or not mapped) left `ClutterStagePrivate.update_scheduled` TRUE in the old 46.x builds. Every later `clutter_stage_schedule_update()` then short-circuits while input events stay queued → **the stage never repaints again**. The X cursor is drawn on a separate cursor plane, so it keeps updating; the X server is alive, the compositor process is alive, and nothing logs an error.

Installed at the time: `libmutter-14-0` / `mutter-common` = **`46.2-1ubuntu0.24.04.18`** — the exact version the SRU test plan calls unpatched (4/6 black first logins in its reproducer). `gnome-shell` = `46.0-0ubuntu6~24.04.18`. `noble-updates` still shipped `.18`; `noble-proposed` had `.19` (a different SRU, no fix); the test build `.20` was in [`ppa:chris-bainbridge/sru`](https://launchpad.net/~chris-bainbridge/+archive/ubuntu/sru), `.21` still pending. The session was X11 (`WaylandEnable=false`); the bug affects X11 and Wayland, local and remote logins.

## Evidence that selects this cause

- `gnome-shell` starts **once**: `Running GNOME Shell (using mutter 46.2) as a X11 window and compositing manager` → `GNOME Shell started` → `Registering session with GDM` → DING init, then goes silent for ~11.5 min until the tty3 VT switch. No second shell, no `X connection to :0 broken` until shutdown.
- **No crash**: no coredump, no `systemd-coredump`, `/var/crash` empty, no shell restart, no OOM.
- **Xorg logs of the failed boot and the next healthy boot are almost identical** (only timestamps/PIDs/loader magic and the shutdown tail differ). Every Xorg warning present in the failed boot (`open /dev/fb0: Permission denied`, `No surface to present from.`, Gallium3D Xa / DRI3) is also present in healthy boots; they cannot explain the one boot that failed.
- `gnome-shell`'s `Can't update stage views actor … needs an allocation` warning count at ~14:10: failed boot **0**, healthy boots **1594** (5h46m boot) and **276** (9-minute boot). Consistent with "stage never updated", not proof (no window was opened in the failed boot).

## Fix / workaround

- **Root fix**: install mutter ≥ `46.2-1ubuntu0.24.04.20` (test PPA above, or the noble-updates SRU when it lands), log out/in or reboot, verify `apt policy libmutter-14-0`. Not applied on this machine at the time of writing; the owner still had to choose between the PPA test build and waiting for the SRU.
- **When it happens, no reboot needed**: `Super+L` then log back in (LP comments) — or `sudo systemctl restart gdm3` from a tty. A full reboot also works if the next boot wins the race.
- **Reduce the trigger**: do not move the pointer during the session handover (boot → desktop). With autologin that means leaving the mouse alone until the desktop paints.

## Transferable lessons

| Lesson | Why it generalises |
|---|---|
| A live X cursor is drawn on a separate plane; it proves X is up, not that the compositor painted | classify a "black screen" by which layer is alive before blaming the GPU |
| A failed boot can be **silent**: the session starts, logs no error, and still never paints | read session-lifecycle lines (`Running`, `started`, `Registering`) and the *absence* of later activity; do not require an error to conclude a failure |
| Warnings present in every boot cannot explain the one boot that failed | diff the old/new Xorg logs and count each warning across healthy boots before building a causal chain |
| Match the package version to the upstream/Launchpad fix state, not to "latest" | `.18` was "up to date" yet unpatched; the fix lived only in a PPA / proposed SRU |

See [`write-up.md`](write-up.md) for the full timeline, the ruled-out alternatives, and the boot-history pattern (a second possible occurrence at the GDM greeter).
