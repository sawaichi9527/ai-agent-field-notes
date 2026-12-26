#!/usr/bin/env bash
# fix-snap-firefox-fcitx.sh
# Relax the snapd-generated AppArmor profile for snap Firefox so fcitx5 Chinese
# input works inside the snap. Snap Firefox talks to host fcitx5 over the session
# bus with a D-Bus *unique* name (e.g. :1.79), but snapd's profile matches peers
# by well-known *name* — which can never match, so every call is denied.
#
# Field note: sawaichi9527/ai-agent-field-notes
#   cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/
#
# Idempotent: safe to re-run. The profile is REGENERATED on every firefox snap
# refresh, so re-run this script after firefox updates (or until snapd ships
# canonical/snapd#17979).
#
# Merge notes (2026-12-26, p53vm01 field run):
#  - ALWAYS reload the profile into the kernel, even when the file already looks
#    relaxed. The observed failure mode was "file relaxed, KERNEL stale" (boot-time
#    load, or an un-relaxed backup overriding the patch), so file-state checks alone
#    cannot decide convergence; an unconditional `apparmor_parser -r` always can.
#  - Elevate via passwordless sudo when available, else pkexec: agent sessions have
#    no tty for `sudo` (same pattern as deploy-fcitx5-rime-onion.sh).
#  - The peer fix alone is NOT the whole policy path (2026-12-26 afternoon): after
#    the peer rules are relaxed, Firefox's fcitx5 portal client still calls
#    org.freedesktop.DBus.Properties.GetAll on the portal inputcontext path, and
#    the generated profile has no rule for that interface there. Add a narrow
#    allow rule for {Get,GetAll} on that path (marker-guarded, idempotent).
#
# Trap B: keep the backup OUTSIDE the profiles directory — snapd loads every file
#   there, and an un-relaxed backup would override the patch at every boot.
# Trap C: a running Firefox does NOT retry a failed input context on its own —
#   fully quit and reopen it after this script.
set -euo pipefail

PROFILE=/var/lib/snapd/apparmor/profiles/snap.firefox.firefox
BACKUP=/var/backups/snap.firefox.firefox.bak-pre-fcitx-fix

[ -f "$PROFILE" ] || { echo "profile not found: $PROFILE (firefox snap removed?)" >&2; exit 1; }

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    env "$@"
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo env "$@"
  else
    pkexec env "$@"
  fi
}

if [ ! -f "$BACKUP" ]; then
  as_root cp "$PROFILE" "$BACKUP"
  echo "backup saved: $BACKUP"
fi

changed=0
if grep -q 'peer=(name=org\.freedesktop\.portal\.Fcitx)' "$PROFILE"; then
  as_root sed -i -e 's/peer=(name=org\.freedesktop\.portal\.Fcitx)/peer=(label=unconfined)/' "$PROFILE"
  echo "relaxed Fcitx portal peer rule"
  changed=1
fi
if grep -q 'peer=(name=org\.freedesktop\.portal\.IBus)' "$PROFILE"; then
  as_root sed -i -e 's/peer=(name=org\.freedesktop\.portal\.IBus)/peer=(label=unconfined)/' "$PROFILE"
  echo "relaxed IBus portal peer rule"
  changed=1
fi

# The generated fcitx block only allows interface=org.fcitx.Fcitx.InputContext1
# on the portal inputcontext path. Firefox's fcitx5 portal client also does a
# Properties.GetAll on that object; without a rule for that interface the call is
# denied (read-only property enumeration — the input methods themselves are
# allowed by the existing rule). Add the narrow allow rule idempotently.
PROPS_MARKER='# p53vm01: allow fcitx portal org.freedesktop.DBus.Properties.GetAll'
if ! grep -qF "$PROPS_MARKER" "$PROFILE"; then
  if grep -q 'Allow access to the Fcitx portal' "$PROFILE"; then
    tmp=$(mktemp)
    awk -v marker="$PROPS_MARKER" '
      { print }
      index($0, "Allow access to the Fcitx portal") > 0 {
        print ""
        print marker
        print "dbus (send)"
        print "      bus=session"
        print "      path=/{,org/freedesktop/portal/}inputcontext/**"
        print "      interface=org.freedesktop.DBus.Properties"
        print "      member={Get,GetAll}"
        print "      peer=(label=unconfined),"
      }
    ' "$PROFILE" > "$tmp"
    as_root cp "$tmp" "$PROFILE"
    rm -f "$tmp"
    echo "added Properties.GetAll rule for the fcitx portal inputcontext path"
    changed=1
  else
    echo "WARN: fcitx portal anchor not found; Properties.GetAll rule not added (profile format changed?)" >&2
  fi
fi

if [ "$changed" -eq 0 ]; then
  echo "profile file already relaxed (kernel reload still performed)"
fi

# Unconditional reload: file state alone cannot tell whether the kernel policy is
# stale; this is what makes the script converge in the observed failure mode.
as_root apparmor_parser -r "$PROFILE"
echo "apparmor reloaded: $PROFILE"

echo
echo "NOTE: fully quit and reopen Firefox afterwards — its libFcitx5GClient does not"
echo "      retry a failed input context on its own (Trap C)."
echo "      Re-run this script after every firefox snap refresh (profile regenerates)."
