#!/usr/bin/env bash
# Token Monitor desktop-entry guard (case 2026-11-02-appimage-dock-gear-linux pattern):
# Gear Lever rebuilds the entry from the AppImage bundle on every re-integration and
# reverts the identity fixes (file name token_monitor.desktop + StartupWMClass
# "Token Monitor" instead of token-monitor) → the dock falls back to the gear icon.
# This script removes any non-canonical entry pointing at the AppImage, then lets the
# template guard reinstall the canonical token-monitor.desktop. Idempotent; safe as a
# systemd user path-unit target (loop converges: no-ops write nothing).
set -u
APPIMAGE="$HOME/Applications/token_monitor.appimage"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
CANONICAL="token-monitor.desktop"
# Machine-local: where guard-desktop-entry.sh and the template live on THIS workstation
# (e.g. ~/workspace-dsh/<workstation>-self-maintenance/). Override with
# TOKEN_MONITOR_GUARD_WORKSPACE when they live elsewhere.
WORKSPACE="${TOKEN_MONITOR_GUARD_WORKSPACE:-$HOME/workspace-dsh/<workstation>-self-maintenance}"
GUARD="$WORKSPACE/guard-desktop-entry.sh"
TEMPLATE="$WORKSPACE/token-monitor.desktop.template"
[ -f "$GUARD" ] && [ -f "$TEMPLATE" ] || {
  echo "token-monitor-dock-fix: guard/template not found under $WORKSPACE — set TOKEN_MONITOR_GUARD_WORKSPACE" >&2
  exit 1
}

# AppImage gone → do nothing; an uninstall must not leave a resurrected launcher.
[ -e "$APPIMAGE" ] || exit 0

for f in "$APPS_DIR"/*.desktop; do
  [ -e "$f" ] || continue
  base="$(basename "$f")"
  [ "$base" = "$CANONICAL" ] && continue
  if grep -qE '^(Exec|TryExec)=.*token_monitor\.appimage' "$f" 2>/dev/null; then
    rm -f "$f"
    echo "token-monitor-dock-fix: removed non-canonical entry $base"
  fi
done

exec "$GUARD" --id "$CANONICAL" --template "$TEMPLATE" --require "$APPIMAGE" --apply