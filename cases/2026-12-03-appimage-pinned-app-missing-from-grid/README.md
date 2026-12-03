# Case: the app "disappeared from the menu" — it was pinned, and Ubuntu hides pinned apps from the grid

**Tool:** Token Monitor 0.103.0 (Electron AppImage) + Gear Lever 4.6.2 (Flatpak) ·
**OS:** Ubuntu 24.04 LTS, GNOME Shell 46.0, X11 · **Date:** 2026-12-03
**Full write-up:** [`write-up.md`](write-up.md) (Chinese, with the exact commands and journal lines)
**Probe:** [`tools/linux/probe-menu-surface.sh`](../../tools/linux/probe-menu-surface.sh) — answers
"which surfaces should this desktop id appear on?" in one run

## Symptom

The user's words: *"after the AppImage self-updated and I rebooted, the shortcut disappeared from
the applications menu."*

What was actually true at the same moment:

- the dock still showed the app (5th icon, the blue Σ), and clicking it launched it;
- `Super` → `token` still found it;
- the entry existed, validated, and `Gio` reported `should_show() == True`;
- the app grid ("Show Applications") did **not** list it — before or after a reboot.

## TL;DR

Nothing was deleted, and no entry was broken. **Ubuntu patches GNOME Shell's app grid to exclude
pinned apps**, so an app can live in the dock and search while being permanently absent from
"Show Applications". That is the design, not a regression:

```js
// /org/gnome/shell/ui/appDisplay.js  (Ubuntu patch, read out of libshell-14.so)
_loadApps() {
    this._appInfoList = Shell.AppSystem.get_default().get_installed().filter(appInfo => {
        ...
        return !this._appFavorites.isFavorite(appInfo.get_id()) &&
            this._parentalControlsManager.shouldShowApp(appInfo);
    });
```

The 1.5 s "blink" people remember from the same afternoon is a second, unrelated event: Gear Lever's
*reload metadata* deletes the AppImage **and** the `.desktop`, then reinstalls them — which also
reverts the `StartupWMClass` / `Icon` fixes from
[`../2026-11-02-appimage-dock-gear-linux/`](../2026-11-02-appimage-dock-gear-linux/).

## The measurement that settles it

Count the surfaces instead of the files:

| Measurement | Value |
|---|---|
| apps with `should_show() == True` (`Gio.AppInfo.get_all()`) | **58** |
| icons visible in the grid, page 1 + page 2 (6 × 4 each) | **44** |
| apps inside the one folder on page 1 ("公用程式" / Utilities) | **10** |
| apps accounted for | **54** |
| remaining apps | **5** |

The 5 remaining apps are exactly `org.gnome.shell favorite-apps`:

```
org.gnome.Nautilus.desktop  firefox_firefox.desktop  org.gnome.Terminal.desktop
org.gnome.SystemMonitor.desktop  token_monitor.desktop
```

Firefox is pinned and also absent from the grid — that is what rules out "Token Monitor is special".

## Ruled out (and how)

| Hypothesis | Test | Result |
|---|---|---|
| The `.desktop` was deleted | `ls`, `desktop-file-validate`, `Gio.DesktopAppInfo.new` | present, valid, loads |
| The reboot broke it | journal around the boot | at 12:44:14, 2 min after boot, `Started app-gnome-token_monitor-<pid>.scope` — gnome-shell launched it, so the entry existed after the reboot |
| GNOME Shell's `ShellApp` cache was stale | restarted the shell (X11: `Alt+F2` → `r`, confirmed by a new `GNOME Shell started at …` journal line) and re-checked the grid | grid still lacked it → not a cache |
| A broken `Exec` / missing icon | `Gio` `should_show()` + icon theme lookup | `True`, icon name resolves |

## The second event: the generator rebuilds the entry

Gear Lever's log for the same session (sanitized):

```console
12:44:37 Reloading metadata for /home/<you>/Applications/token_monitor.appimage
12:44:37 Removing  /home/<you>/Applications/token_monitor.appimage
12:44:37 Trashing ... failed! Removing it instead...
12:44:37 g-io-error-quark: Failed to open .../token_monitor.appimage (26)     # ETXTBSY
12:44:37 Removing  /home/<you>/.local/share/applications/token_monitor.desktop
12:44:39 Installing appimage: /tmp/it.mijorus.gearlever-.../tmp.appimage
```

`(26)` is `ETXTBSY`: the file was **running** (launched at 12:44:14), so trashing failed and it was
unlinked instead. The rebuilt entry came back with `StartupWMClass=Token Monitor` (the app's real
`WM_CLASS` is `token-monitor`) and `Icon=` an absolute path instead of the theme name — the exact
regression documented in the 2026-11-02 case.

## Fix / decision

There is no bug to fix for the grid. The choice is either/or on Ubuntu:

| Want | Do | Cost |
|---|---|---|
| icon in the dock (what the user had) | leave it pinned | it is not in "Show Applications"; use the dock or `Super` search |
| icon in the app grid | unpin it (dock icon → *Unpin*) | the dock icon disappears |

Kept pinned. Additionally restored the two fields the generator had reverted, and re-armed the
self-heal so the next AppImage update cannot leave a half-fixed entry:

```ini
# ~/.local/share/applications/token_monitor.desktop
Icon=token-monitor
StartupWMClass=token-monitor
```

```bash
# template-driven guard (tools/linux/guard-desktop-entry.sh) + a user path unit
systemctl --user enable --now token-monitor-entry.path token-monitor-entry.service
```

The guard keeps the entry content in `~/.config/token-monitor-guard/token_monitor.desktop` and
reinstalls it whenever Gear Lever deletes or rewrites the entry; `--check` on it is also the cheapest
regression test after an AppImage update.

## Verify

```console
$ tools/linux/probe-menu-surface.sh token_monitor.desktop
loadable     : yes
should_show  : True
pinned       : yes (position 5)
grid hides favorites: yes
verdict      : BY DESIGN — pinned, and this shell's grid drops pinned apps.
               visible on: dock, search (Super), alt-tab
               NOT visible in: Show Applications
```

## Related

- [`../2026-11-02-appimage-dock-gear-linux/`](../2026-11-02-appimage-dock-gear-linux/) — the gear
  icon / `StartupWMClass` problem, and the guard that keeps the generated entry correct
- [`../2026-11-13-token-monitor-menu-click-noop/`](../2026-11-13-token-monitor-menu-click-noop/) —
  same app, but the click really did nothing (process lifetime, not visibility)
- [Playbook 0028](../../playbooks/0028-missing-menu-entry-is-a-surface-question.md) — the method
- [Playbook 0006](../../playbooks/0006-window-identity-not-icon.md) — when the icon *is* wrong
