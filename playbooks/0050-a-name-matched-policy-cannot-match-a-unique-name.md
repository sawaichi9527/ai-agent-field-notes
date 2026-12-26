# A name-matched policy cannot match a unique name

Security and routing policies identify peers in one of two ways: by a **well-known name**
(`peer=(name=org.freedesktop.portal.Fcitx)`, a firewall rule on a service name, an ACL entry)
or by **label/credential**. When the peer actually connects under a **unique name** — D-Bus
`:1.79`, an ephemeral port, a per-connection token — a name-matched rule silently never
matches. The failure mode is not an error in the policy; it is a denial (or a miss) with the
policy looking perfectly correct.

## The rule

**Before trusting any name-matched rule, verify the name the peer actually registers.**

1. Read the denial/miss record for the **peer identity field**, not the rule: on AppArmor/dbus
   the DENIED line carries `peer_pid=` and `name=":1.x"` — map `peer_pid` back to the real
   service (`ps -p <peer_pid>`), don't assume from the rule text.
2. Inspect live bus/registry state (`busctl --user list`, `ss -x`, the service's own
   registration), not the policy file — the policy file states an *assumption* about the peer,
   the live state states the *fact*.
3. If the two disagree, the fix is on one side only: make the client register the well-known
   name (upstream fix direction), or relax the rule to label/credential matching (workaround
   direction). Document which one you did, because generated artifacts (snapd profiles,
   cloud-IAM synthesised rules) **regenerate** and will revert the workaround on the next
   refresh.

## Worked example (2026-12-26)

Snap Firefox (core26 runtime) could not use fcitx5: the generated AppArmor profile matched
`peer=(name=org.freedesktop.portal.Fcitx)`, while fcitx5's GTK im module sent its D-Bus
messages under a unique name. Every `CreateInputContext`/`Version` call was denied; the
journal DENIED line showed `peer_pid=<fcitx5-pid> peer_label="unconfined"` with
`name=":1.79"`, proving the mismatch. Workaround: relax to `peer=(label=unconfined)` +
`apparmor_parser -r`; must be re-applied after every firefox snap refresh because snapd
regenerates the profile. See
[cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name](../cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/).

## Corollaries

- **Two layers failing silently look like one bug.** The same machine also had stale session
  environment variables (`XMODIFIERS=@im=ibus`); fixing them changed the code path but not the
  outcome. Verify the end-to-end artefact (typed characters), never a single configuration
  layer.
- **A probe tool's own usage string beats your memory of it.** `rime_deployer --build
  [user] [shared] [staging]` invoked in the wrong positional order produced convincing fake
  errors (`symbols` not loadable, dictionary compile failure) that vanished with correct
  arguments.- **A loader that loads a whole directory makes your own files part of the loaded set.**
  `snapd.apparmor.service` parses every file under `/var/lib/snapd/apparmor/profiles/`,
  so a backup copy of the unpatched profile kept the old policy winning at every boot even
  though the live file was fixed. Put backups/staging outside the generated directory, and
  remember load order decides the winner when two files declare the same profile name.
- **Audit rate limiting can silence the evidence.** `kauditd_printk_skb: N callbacks
  suppressed` means N denials were dropped before reaching the log; an empty DENIED grep is
  a false negative until that line is checked.
