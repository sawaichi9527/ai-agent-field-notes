# Case: Flatpak + Gear Lever AppImage deployment on Ubuntu 24.04.5 — user scope is the optimal solution, and the dock-gear identity fix re-applied on Token Monitor 0.114.0

**Tool:** flatpak 1.14.6 + Gear Lever 4.6.2 (user scope) + Token Monitor 0.114.0 AppImage ·
**OS:** Ubuntu 24.04.5 LTS (GNOME 46, X11) · **Date:** 2026-12-26
**Full write-up:** [`write-up.md`](write-up.md) (Chinese — step-by-step verification against the
reference guide, the comparison checklist for other VMs, and the verification log)
**Reusable artifacts:** [`token-monitor.desktop.template`](token-monitor.desktop.template) ·
[`token-monitor-dock-fix.sh`](token-monitor-dock-fix.sh) (path-unit wrapper)

## What this case is for

A comparison baseline. The reference guide (Javis/token-monitor: Flatpak + Flathub + Gear Lever
+ libfuse2t64 + download/verify + `gearlever --integrate`) was followed on this machine and every
step verified against the live state. Agents on other VMs can run the checklist in write-up §6
and treat any divergence as an item to fix.

## Verified state (this machine)

| Guide step | State | Verdict |
|---|---|---|
| flatpak + Flathub (`--user`) | flatpak 1.14.6, `flathub` user remote | ✅ |
| Gear Lever + alias | 4.6.2, **user scope only** (`flatpak list --system` empty), alias in `~/.bashrc` | ✅ |
| libfuse2t64 | 2.9.9 installed | ✅ |
| AppImage + sha512 | 0.114.0 in `~/Applications/`, executable (user's manual download) | ✅ |
| `gearlever --integrate` | logged 15:56; one record in `gearlever.conf`; icon extracted; entry generated | ✅ |

**Optimal solution:** user-scope install, exactly one copy. The guide's own note says a
single-user desktop needs no system scope; the guide's second, non-`--user` install line is a
no-op when the user copy already exists. Other VMs with a system-scope duplicate can
`flatpak uninstall --system` it (optional; one scope is cleaner).

## Guide-vs-reality divergences (do not "fix" these)

- The guide says integration lands the file in `~/AppImages/`; this machine's Gear Lever uses
  `~/Applications/`. Version behaviour — entry + conf agree, leave it.
- `gearlever --list-installed` prints **two rows** for one AppImage (`[0.114.0]` and
  `[Not specified]`) — a CLI display artifact; `gearlever.conf` holds exactly one record.
  Compare the backend record count, not the rendered rows.
- OpenCode is not installed here, so the widget's OpenCode token count reads 0 — expected per
  the guide's own note (the scan engine finds no OpenCode 1.2+ SQLite), not an install fault.

## The dock gear, re-applied on 0.114.0

The upstream bug is still unfixed in 0.114.0: the bundled `token-monitor.desktop` carries
`StartupWMClass=Token Monitor` while the app id is `token-monitor`, and Gear Lever derives the
installed file name from `Name` (`token_monitor.desktop`) — both GIO resolution rules miss, so
the dock falls back to the Yaru gear. Baseline probe: `rule 1 MISS / rule 2 MISS / 0 entries →
FAIL (exit 1)`.

Fix, using the generalized repo tooling rather than the 2026-11-02 case's bespoke script:

1. canonical entry `token-monitor.desktop` installed from
   [`token-monitor.desktop.template`](token-monitor.desktop.template) via
   [`guard-desktop-entry.sh --apply`](../../tools/linux/guard-desktop-entry.sh)
   (`desktop-file-validate: OK`);
2. the underscore duplicate removed;
3. a path unit (`token-monitor-dock-fix.{path,service}`, `PathModified=%h/.local/share/applications`,
   enabled with `graphical-session.target`) running the wrapper
   [`token-monitor-dock-fix.sh`](token-monitor-dock-fix.sh): drop any non-canonical entry whose
   Exec/TryExec points at the AppImage, then re-run the guard. Both no-op when the AppImage is
   gone, so an uninstall leaves no resurrected launcher.

Post-fix probe: `rule 1 FOUND / rule 2 token-monitor / 1 entry / icon_ok=True → RESOLVED
(exit 0)`. Simulated Gear Lever rewrite (wrong entry written at 18:53:26): removed and the
canonical entry confirmed **within the same second** (the 2026-11-02 case measured 4 s). Loop
convergence: wrapper and guard write only on difference, so a no-op run changes nothing and does
not retrigger.

Root cause, upstream references, and the two-rule model:
[`cases/2026-11-02-appimage-dock-gear-linux/`](../2026-11-02-appimage-dock-gear-linux/) ·
[playbook 0006](../../playbooks/0006-window-identity-not-icon.md).

Re-verified end-to-end by an agent from a bare state on a second VM (p53vm01,
2026-12-26): every §6 item green, visual confirmation done. Two operational divergences the
reference guide does not mention are recorded in write-up §8: `gearlever --integrate` asks
an interactive `(y/N)` and dies on EOF in a tty-less agent session (pipe `y`), and Gear
 Lever's AppImage copy location varies by version (`~/AppImages/` vs `~/Applications/`),
so template/wrapper paths must be adapted per machine.

## Comparison checklist for other VMs

Write-up §6 has the exact commands with expected output (flatpak/remotes, single-scope Gear
Lever, libfuse2t64, AppImage location, entry identity `token-monitor.desktop` +
`StartupWMClass=token-monitor`, `probe-desktop-match.sh` → `RESOLVED`, guard unit active,
simulated-rewrite test). **The invariant to compare is: correct-identity entry present +
auto-repair active — not the exact implementation.** The 2026-11-02 case's original guard and
this case's generalized combination both converge to the same state; where both exist, the probe
passing is the criterion.

Final check is visual: launch the app — dock/menu icon must be the blue Σ, not the gear. On this
machine Token Monitor is not in the dock favorites; pin it via right-click → Add to Favorites.