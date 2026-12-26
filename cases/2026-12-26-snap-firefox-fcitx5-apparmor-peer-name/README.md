# Case: Snap Firefox types English only — fcitx5 works everywhere else, but the snap's AppArmor profile matches peers by name

**Tool:** firefox snap 162.0.2-1 (rev 9387, core26 + gnome-core26 runtime) + fcitx5 5.1.7 + fcitx5-rime · **OS:** Ubuntu 24.04 (GNOME 46, X11) · **Date:** 2026-12-26
**Full write-up:** [`write-up.md`](write-up.md)

## Symptom

Chinese input (fcitx5 + Rime bopomofo) works in every native app, but the snap version of
Firefox accepts only ASCII. The journal shows the giveaway:

```
firefox: Create input context failed: GDBus.Error:...AccessDenied:
An AppArmor policy prevents this sender from sending this message...
interface="org.freedesktop.IBus" member="CreateInputContext"
```

## Root cause

Two independent layers had to be fixed; fixing only the first one still leaves English-only (a third,
read-only residual — a rule-coverage gap for `Properties.GetAll` — is covered in write-up §10):

1. **Stale session environment** (necessary but not sufficient). The login session started
   before `im-config` was switched to fcitx5, so the snap ran with `XMODIFIERS=@im=ibus` and
   no `GTK_IM_MODULE`. A reboot applied `GTK_IM_MODULE=fcitx`, `XMODIFIERS=@im=fcitx`.
2. **AppArmor peer-name matching vs D-Bus unique names** (the real blocker). The fcitx5 GTK
   im module (`im-fcitx5.so` from the gnome-core26 runtime) talks to the host fcitx5 over the
   session bus using a **unique name** (`:1.79`), while the snapd-generated profile matches:

   ```
   peer=(name=org.freedesktop.portal.Fcitx),
   ```

   A name-matched rule can never match a unique name → every call is denied:

   ```
   dbus-daemon: apparmor="DENIED" operation="dbus_method_call" bus="session"
     path="/org/freedesktop/portal/inputmethod"
     interface="org.fcitx.Fcitx.InputMethod1" member="Version"
     pid=3261 label="snap.firefox.firefox" peer_pid=2552 peer_label="unconfined"
   ```

   Known upstream: [ubuntu/gnome-sdk#390](https://github.com/ubuntu/gnome-sdk/issues/390),
   [Launchpad #2173942](https://bugs.launchpad.net/ubuntu/+source/snapd/+bug/2173942),
   [Mozilla Bug 2091924](https://bugzilla.mozilla.org/show_bug.cgi?id=2091924).
   The client-side fix ([fcitx/fcitx5-gtk#47](https://github.com/fcitx/fcitx5-gtk/pull/47),
   merged 2026-11-18) and the snapd-side fix
   ([canonical/snapd#17979](https://github.com/canonical/snapd/pull/17979)) were not in
   snapd 2.78+ubuntu24.04 at the time of writing.
3. **Rule coverage beyond the peer (residual, 2026-12-26 afternoon).** After the peer fix, Firefox
   still sends `org.freedesktop.DBus.Properties.GetAll` on `/org/freedesktop/portal/inputcontext/N`;
   the generated profile only allows `interface=org.fcitx.Fcitx.InputContext1` on that path, so the
   read-only property enumeration is still denied (2–6 per boot). It is not the input blocker; the
   idempotent script now adds a narrow `{Get,GetAll}` rule. Details in write-up §10.

## Fix (workaround until snapd ships the fix)

Relax the generated profile's peer match from name to label, then reload:

```bash
sudo sed -i 's/peer=(name=org\.freedesktop\.portal\.Fcitx)/peer=(label=unconfined)/' \
  /var/lib/snapd/apparmor/profiles/snap.firefox.firefox
sudo apparmor_parser -r /var/lib/snapd/apparmor/profiles/snap.firefox.firefox
```

Then fully quit and reopen Firefox. **The profile is regenerated on every firefox snap
refresh — re-apply after updates.** The idempotent helper script now lives in the companion case:
[`fix-snap-firefox-fcitx.sh`](../2026-12-26-fcitx5-rime-onion-deploy-ubuntu-2404/fix-snap-firefox-fcitx.sh).
It applies the peer relaxation, the residual `Properties.GetAll` rule (write-up §10), and always
reloads.

## Verification that actually works

| Signal | Meaning |
|---|---|
| `journalctl -k -b \| grep 'apparmor="DENIED"'` shows no `dbus_method_call` for the firefox profile | policy path open |
| Typing bopomofo in Firefox produces candidates | end-to-end |
| `tr '\0' '\n' < /proc/<firefox-pid>/environ \| grep IM_MODULE` | env layer correct (necessary, not sufficient) |

## Transferable lessons

| Lesson | Why it generalises |
|---|---|
| A generated policy that matches peers **by name** breaks when the peer uses a **unique name**; the DENIED line's `peer_pid=` (not the name) identifies the real service | applies to any AppArmor/dbus/firewall/ACL policy with name-based peer matching |
| "The env vars are now correct" ≠ "the path works" — two layers (session env, policy match) each fail silently on their own | always verify the end-to-end artefact, not the configuration |
| `rime_deployer --build [user] [shared] [staging]` — wrong positional order produces convincing but fake errors (`symbols` not loadable, `luna_pinyin failed`) | probe tools with their own usage string; a "failing" deploy can be a mis-invoked one |
| Ubuntu's fcitx5 package ships no Logging addon; run fcitx5 as a `Type=dbus` systemd **user** service (`BusName=org.fcitx.Fcitx5`, `PartOf=graphical-session.target`) to get persistent logs in the journal | any daemon launched only via XDG autostart has its stderr collected by nothing |
