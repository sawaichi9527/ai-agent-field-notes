#!/usr/bin/env bash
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
# Trap B from the field note: keep the backup OUTSIDE the profiles directory —
# snapd loads every file there and the un-relaxed backup would override the patch.
set -euo pipefail

PROFILE=/var/lib/snapd/apparmor/profiles/snap.firefox.firefox
BACKUP=/var/backups/snap.firefox.firefox.bak-pre-fcitx-fix

[ -f "$PROFILE" ] || { echo "profile not found: $PROFILE"; exit 1; }

if [ ! -f "$BACKUP" ]; then
  cp "$PROFILE" "$BACKUP"
  echo "backup saved: $BACKUP"
fi

if sed -i \
  -e 's/peer=(name=org\.freedesktop\.portal\.Fcitx)/peer=(label=unconfined)/' \
  -e 's/peer=(name=org\.freedesktop\.portal\.IBus)/peer=(label=unconfined)/' \
  "$PROFILE"; then
  echo "profile relaxed"
fi

apparmor_parser -r "$PROFILE"
echo "apparmor reloaded: $PROFILE"
echo "NOTE: fully quit and reopen Firefox afterwards — its libFcitx5GClient does not retry on its own (Trap C)."