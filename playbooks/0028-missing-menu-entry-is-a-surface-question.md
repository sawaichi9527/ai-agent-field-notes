# Playbook 0028 — "It disappeared from the menu" is a surface question, not a file question

**Applies to:** any Linux desktop with a launcher (GNOME/Ubuntu first, but the reasoning is
tool-agnostic), especially apps whose entry is *generated* by an integration tool (Gear Lever,
AppImageLauncher, `appimaged`).
**Answers:** the user says an app vanished from the applications menu. Is the entry gone, is the
shell hiding it, or was it never supposed to be listed there?

## Why this is a different question from 0006 and 0013

- [0006](0006-window-identity-not-icon.md) is about a **wrong icon** → identity.
- [0013](0013-menu-click-noop-is-a-lifetime-question.md) is about a **click doing nothing** → the
  process died after starting.
- This one is about **visibility**: nothing is wrong with the entry, the process, or the icon. The
  app is simply not on the surface the user is looking at. Fixing the entry cannot help, and
  "fixing" a valid entry is how you create the next bug.

## Step 1 — name the surface

| Surface | What feeds it | Can it legitimately lack the app? |
|---|---|---|
| Dock / taskbar | `org.gnome.shell favorite-apps` + `ShellAppSystem` | yes — the app may not be pinned |
| "Show Applications" grid | `ShellAppSystem.get_installed()` **filtered** | **yes — Ubuntu drops pinned apps** |
| Search (`Super` + typing) | `g_desktop_app_info_search()` (GIO, not the shell's cache) | no, if the entry loads |
| Alt-Tab | running windows only | yes, if it is not running |
| File manager "Open with" | GIO | no, if the entry loads |

Ask which one is empty, then check the *others*. If the app shows up in search or on the dock, the
entry is fine and the investigation is over before it starts.

## Step 2 — four measurements, in this order

| # | Question | Command | If it fails |
|---|---|---|---|
| 1 | Does the entry load in GLib? | `desktop-file-validate <file>`; `Gio.DesktopAppInfo.new(<id>)` | the entry is invalid → 0006 |
| 2 | Would GIO show it? | `info.should_show()` | `NoDisplay=`/`Hidden=`/`OnlyShowIn=` → fix the entry, not the shell |
| 3 | Is it pinned? | `gsettings get org.gnome.shell favorite-apps` | — |
| 4 | Does *this* shell's grid filter pinned apps? | read `appDisplay.js` (below) | — |

[`tools/linux/probe-menu-surface.sh`](../tools/linux/probe-menu-surface.sh) does all four and prints
a verdict.

## Step 3 — read the filter the shell actually runs

Docs describe upstream GNOME. Distributions patch it. The JS is compiled into the shell library as
a gresource, not shipped as files:

```bash
for res in /usr/lib/gnome-shell/libshell-*.so /usr/lib/gnome-shell/gnome-shell /usr/bin/gnome-shell; do
  gresource extract "$res" /org/gnome/shell/ui/appDisplay.js >/tmp/appDisplay.js 2>/dev/null \
    && [ -s /tmp/appDisplay.js ] && break
done
grep -n -B8 'isFavorite(appInfo.get_id())' /tmp/appDisplay.js
```

Ubuntu's answer:

```js
return !this._appFavorites.isFavorite(appInfo.get_id()) &&
    this._parentalControlsManager.shouldShowApp(appInfo);
```

So on Ubuntu a pinned app is **permanently** absent from the grid. It is not a cache, not a broken
entry, and not something a reboot changes.

## Step 4 — count surfaces instead of inspecting files

The fastest way to see a filter you did not know about:

```text
apps with should_show() == True      : 58
icons on grid page 1 + page 2 (6x4)  : 44
apps inside the one folder           : 10
remaining                            :  5   <- exactly the 5 favorites
```

Always include a **control**: pick a second app with the same property (here: Firefox, also pinned,
also missing). If the control behaves the same way, the property — not the app — is the cause.

## Step 5 — a generated entry makes "the file disappeared" an *event*

With Gear Lever / AppImageLauncher, the `.desktop` is an output that gets deleted and recreated on
every re-integration. So:

1. read the generator's own log and take its timestamps;
2. compare them with the user's story — "after the update and reboot" is a causal claim, and the log
   usually dates a different moment (here: a *reload metadata* 2 minutes after boot, while the app
   was running, `ETXTBSY` on trash, `unlink` instead);
3. check whether the rebuild also **reverted hand fixes** (`StartupWMClass`, `Icon`). If a generator
   owns the file, a manual edit is a temporary fix by definition — pair it with a guard
   ([0006](0006-window-identity-not-icon.md) shows the user path unit).

**Rule:** don't attribute to a reboot what a log can date.

## Step 6 — answer, then decide; don't "fix" both sides

On Ubuntu it is either/or:

- keep the dock pin → the grid will never list it; teach the user dock + search;
- unpin → the grid lists it, the dock icon goes away.

A second `.desktop` with a different id makes both appear, at the cost of a duplicate app in search,
Alt-Tab and "Open with". Mention it as the answer to "is there really no way", and recommend against it.

## Evidence

- [`cases/2026-12-03-appimage-pinned-app-missing-from-grid/`](../cases/2026-12-03-appimage-pinned-app-missing-from-grid/) —
  58/44/10/5 arithmetic, the patched `_loadApps()`, the ruled-out ShellApp cache, the Gear Lever log
- [`tools/linux/probe-menu-surface.sh`](../tools/linux/probe-menu-surface.sh) — the four measurements
  in one read-only run
- [`tools/linux/guard-desktop-entry.sh`](../tools/linux/guard-desktop-entry.sh) — the template-driven
  repair a path unit runs, and its `--check` mode for a post-update regression test
- [`cases/2026-11-02-appimage-dock-gear-linux/`](../cases/2026-11-02-appimage-dock-gear-linux/) — the
  same generator "rebuild reverts the fix" trap, with the guard

## Limits

- The grid filter is Ubuntu's patch (verified on GNOME Shell 46.0 / Ubuntu 24.04). Stock GNOME and
  other distributions show every `should_show` app, pinned or not — always read the local
  `appDisplay.js` rather than assuming.
- Third-party extensions (dash-to-dock forks, app-grid tweaks) can filter the grid too; if the filter
  is not in `appDisplay.js`, list the enabled extensions before blaming the shell.
- Wayland has no `Alt+F2` → `r` equivalent: proving/disproving a stale `ShellApp` there costs a
  logout, which is why the surface check (steps 1–4) comes first.
