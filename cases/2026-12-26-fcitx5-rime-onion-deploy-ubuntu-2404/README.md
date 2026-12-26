# Case: Deploying fcitx5 + Rime + the Onion (洋蔥) plus scheme on Ubuntu 24.04 — an agent-runnable SOP, and the snap-Firefox layer the reference flow never mentions

**Tool:** fcitx5 5.1.7 + fcitx5-rime 5.1.4 + librime 1.10.0 + Onion_Rime_Files
`release_20261223` (注音洋蔥plus版) · **OS:** Ubuntu 24.04.5 LTS (GNOME 46, X11) · **Date:** 2026-12-26
**Full write-up:** [`write-up.md`](write-up.md) (Chinese — exact commands, step-by-step comparison
against the reference flow, 24.04-vs-26.04 table, verification log)
**Reusable recipes:** [`deploy-fcitx5-rime-onion.sh`](deploy-fcitx5-rime-onion.sh) ·
[`fix-snap-firefox-fcitx.sh`](fix-snap-firefox-fcitx.sh)

## What this case is for

The reference four-step flow for this stack (install packages → set the default IM
framework → drop in the Onion scheme files → redeploy) is correct, and this deployment
followed it step for step. But it is written for **a human at a GUI**: it says `sudo`,
"click Deploy in the tray", "add Rime in the config tool", and it stops before the one
layer that decides whether the machine can actually type Chinese in snap Firefox.

This case records the **agent-executable version**: where each GUI step needs a headless
branch, what to check instead of clicking, and the hidden second layer. Hand an agent the
write-up and ask it to deploy; it should finish without asking for process details.

## Reference flow vs agent-run reality

| Step | Reference (human/GUI) | Agent-runnable equivalent | Why it differs |
|---|---|---|---|
| 1. Packages | `sudo apt purge fcitx*; sudo apt install -y fcitx5 fcitx5-config-qt fcitx5-frontend-all fcitx5-rime rime-data-bopomofo` | Pre-check with `dpkg-query` (purge only if legacy fcitx exists); `pkexec env DEBIAN_FRONTEND=noninteractive apt-get install -y …` | The agent session's `sudo` wants a password with no tty; `pkexec` raises the user's desktop polkit dialog. `librime-plugin-lua` arrives as an fcitx5-rime dependency — verify, don't add |
| 2. Default framework | `im-config -n fcitx5`; copy the desktop entry to `~/.config/autostart/`; three exports in `~/.profile`; re-login | Identical, **plus** a systemd user service (`Type=dbus`, `BusName=org.fcitx.Fcitx5`) replacing the XDG autostart copy | Ubuntu's fcitx5 ships no Logging addon and XDG autostart collects no stderr; the service puts `journalctl --user -u fcitx5` to work. Trap: a stale instance holds the D-Bus name and the new one exits 0 — kill first |
| 3. Scheme files | `git clone` + `sort_rime_file.py`; add Rime in `fcitx5-config-qt` | Download the release zip (pre-split per scheme, no Python); `cp -a` the scheme folder into `~/.local/share/fcitx5/rime/`; **check** `~/.config/fcitx5/profile` — rime was auto-added on this machine (`DefaultIM=rime`), the GUI step is conditional | The 238 MB release zip is already organised; cloning the 1.1 GB repo and running the sort script is optional |
| 4. Deploy | Tray menu → Rime → Deploy; `fcitx5-diagnose` if windows misbehave | `rime_deployer --build ~/.local/share/fcitx5/rime /usr/share/rime-data ~/.local/share/fcitx5/rime/build` (≈4–5 min for the plus scheme), then restart the service | The positional order user→shared→staging is a trap: a wrong order yields convincing fake errors. `fcitx5-remote -r` is the other headless trigger |
| (missing) snap Firefox | not mentioned | Relax the generated AppArmor profile's peer rule and reload; fully restart Firefox | See below |

## The hidden second layer: snap Firefox

With all four steps done, native apps type Chinese but **snap Firefox accepts only
English**. The snapd-generated profile matches the peer by well-known *name*
(`peer=(name=org.freedesktop.portal.Fcitx)`) while fcitx5's GTK im module talks under a
D-Bus *unique name* — name matching can never match, every call is denied. Full root
cause, evidence, and the traps (profile regenerates on every firefox snap refresh;
a backup left inside the profiles directory overrides the patch at boot; the running
Firefox does not retry a failed input context; and a *file-relaxed-but-kernel-stale*
gap, where the on-disk profile already looks fixed while the kernel still enforces the
old policy — so the fix script always reloads instead of deciding from file state)
live in the companion case:

- [`cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/`](../2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/)
- [playbook 0050](../../playbooks/0050-a-name-matched-policy-cannot-match-a-unique-name.md)

`fix-snap-firefox-fcitx.sh` in this directory is the idempotent fix; re-run it after
every firefox snap update. When verifying "no DENIED in the kernel log", first check for
`kauditd_printk_skb: … callbacks suppressed` — audit rate-limiting can swallow the
denials and produce a false negative.

The script also adds the narrow `org.freedesktop.DBus.Properties.GetAll` rule on the portal
inputcontext path (2026-12-26 afternoon addendum; see the companion case's write-up §10): the peer
relaxation alone left that read-only property enumeration denied.

## Verification (all passed 2026-12-26)

| Layer | Check | Expected |
|---|---|---|
| session env | `tr '\0' '\n' < /proc/$(pgrep -o gnome-shell)/environ \| grep -E 'IM_MODULE\|XMODIFIERS'` | all three `fcitx` (only after re-login) |
| service | `systemctl --user status fcitx5` | active, auto-starts after re-login |
| engine | `journalctl --user -u fcitx5 \| grep 'Loaded addon rime'` | one line |
| deployment | `ls ~/.local/share/fcitx5/rime/build \| wc -l` | ≈58 for the plus scheme |
| snap im module | `grep fcitx ~/snap/firefox/common/.cache/immodules/immodules.cache` | `im-fcitx5.so` present |
| AppArmor | `journalctl -k -b \| grep 'apparmor="DENIED"'` (check kauditd suppression first) | no firefox inputmethod/fcitx/ibus denials |
| end-to-end | type bopomofo in Firefox or a native app | candidate window, Chinese commits |

## Known limits

- The Onion release notes ask for a librime core **after Oct 14 2024** for full
  functionality; Ubuntu 24.04 ships librime 1.10.0 (2023 base). Deployment compiled with
  zero errors and bopomofo input works end-to-end on this exact combination (the
  companion case verified it too). The Onion release's `主程式` folder carries only
  Windows/macOS prebuilts — a newer Linux librime means building it yourself.
- `portalsettingmonitor … NotFound` in the fcitx5 log is benign.
- `~/.local/share/fcitx5/rime/sync/` snapshots grow with use (155 MB seen in the
  companion case); safe to delete when no backup is needed.

## Ubuntu 26.04.1 (Wayland) — do not cross-copy

The 26.04 flow differs in four substantive ways: `environment.d` alone is unreliable
under GNOME Wayland (gnome-session snapshots the environment first, GNOME then overrides
`GTK_IM_MODULE`), so it uses a double-insurance `~/.profile` injection; it masks the
ibus services and clears GNOME's input-source hotkeys; it installs the per-toolkit
frontend packages individually; and it needs the Kimpanel GNOME extension for correct
candidate-window placement. Full comparison table: write-up §5.
