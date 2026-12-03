#!/usr/bin/env bash
# STATUS : proven
# PLATFORM: linux
# NEEDS  : python3 + PyGObject (gi) + Gio typelib; gsettings; gresource (glib-2.0-bin)
# ANSWERS: given a desktop id — is the entry loadable, is it pinned to the dock, and does THIS
#          shell's "Show Applications" grid filter it out on purpose? i.e. which surfaces is the
#          app supposed to appear on, and is its absence a bug or the design?
# SIDE EFFECTS: none, read-only
# USED BY: playbooks/0028-missing-menu-entry-is-a-surface-question.md,
#          cases/2026-12-03-appimage-pinned-app-missing-from-grid/
#
# Usage:
#   probe-menu-surface.sh <desktop-id>
#
#   <desktop-id>   e.g. token_monitor.desktop
#
# Exit code:
#   0 = the entry loads (the verdict line says which surfaces show it)
#   1 = the entry does not load (GLib returns null), so no surface can show it
#   2 = usage or environment error
#
# Why this exists: "the app disappeared from the menu" is ambiguous. The dock, the app grid,
# search and alt-tab are four different surfaces fed by two different queries, and Ubuntu patches
# the grid to exclude pinned apps. This probe answers the surface question before anyone edits a
# .desktop file — the common failure mode is "fixing" a valid entry.

set -u

if [ "$#" -ne 1 ]; then
    sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
fi

DESKTOP_ID="$1"

command -v python3 >/dev/null || { echo "ERROR: python3 missing" >&2; exit 2; }

# --------------------------------------------------------------------------
# 1. Does the entry load? (GLib's view — the same source the shell reads)
# --------------------------------------------------------------------------
ENTRY_INFO=$(python3 - "$DESKTOP_ID" <<'PY'
import sys
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio

did = sys.argv[1]
try:
    info = Gio.DesktopAppInfo.new(did)
except (TypeError, Exception):
    info = None
if info is None:
    print("LOADABLE\tno")
    sys.exit(1)

def g(key):
    try:
        return info.get_string(key) or ""
    except Exception:
        return ""

print("LOADABLE\tyes")
print("NAME\t%s" % (info.get_name() or ""))
print("SHOULD_SHOW\t%s" % info.should_show())
print("FILENAME\t%s" % (info.get_filename() or ""))
print("EXEC\t%s" % (info.get_commandline() or ""))
print("STARTUPWMCLASS\t%s" % g("StartupWMClass"))
print("ICON\t%s" % (info.get_icon().to_string() if info.get_icon() else ""))
PY
) || {
    LOADABLE="no"
}
LOADABLE=$(printf '%s\n' "$ENTRY_INFO" | awk -F'\t' '$1=="LOADABLE"{print $2}')

field() { printf '%s\n' "$ENTRY_INFO" | awk -F'\t' -v k="$1" '$1==k{print $2; exit}'; }

echo "desktop id   : $DESKTOP_ID"
if [ "${LOADABLE:-no}" != "yes" ]; then
    echo "loadable     : NO (GLib/Gio returns null — the shell cannot show it on any surface)"
    echo "               likely: missing Type=/Exec=/Name=, or not in an XDG data dir"
    echo "verdict      : ENTRY INVALID"
    exit 1
fi

echo "loadable     : yes"
echo "name         : $(field NAME)"
echo "should_show  : $(field SHOULD_SHOW)   (Gio.AppInfo.should_show() — hidden/nodisplay/OnlyShowIn)"
echo "entry file   : $(field FILENAME)"
echo "exec         : $(field EXEC)"
echo "startup wm   : $(field STARTUPWMCLASS)"
echo "icon         : $(field ICON)"

# --------------------------------------------------------------------------
# 2. Is it pinned? (GNOME: org.gnome.shell favorite-apps; Ubuntu Dock reuses it)
# --------------------------------------------------------------------------
PINNED="no"
POSITION=""
FAVORITES_RAW=$(gsettings get org.gnome.shell favorite-apps 2>/dev/null || echo "[]")
if printf '%s' "$FAVORITES_RAW" | grep -q "'$DESKTOP_ID'"; then
    PINNED="yes"
    POSITION=$(printf '%s' "$FAVORITES_RAW" | tr ',' '\n' | grep -n "'$DESKTOP_ID'" | cut -d: -f1)
fi
echo "pinned       : $PINNED${POSITION:+ (position $POSITION)}"

# --------------------------------------------------------------------------
# 3. Does this shell's app grid exclude pinned apps?
#    Ubuntu patches appDisplay.js: _loadApps() filters `!isFavorite(id)`.
# --------------------------------------------------------------------------
GRID_EXCLUDES_FAVORITES="unknown"
GRID_SOURCE=""
TMP=$(mktemp) || exit 2
trap 'rm -f "$TMP"' EXIT
for RES in /usr/lib/gnome-shell/libshell-*.so /usr/lib/gnome-shell/gnome-shell /usr/bin/gnome-shell; do
    [ -e "$RES" ] || continue
    if gresource extract "$RES" /org/gnome/shell/ui/appDisplay.js >"$TMP" 2>/dev/null && [ -s "$TMP" ]; then
        GRID_SOURCE="$RES"
        break
    fi
done

if [ -n "$GRID_SOURCE" ]; then
    if grep -q 'isFavorite(appInfo.get_id())' "$TMP"; then
        GRID_EXCLUDES_FAVORITES="yes"
    else
        GRID_EXCLUDES_FAVORITES="no"
    fi
    echo "grid source  : $GRID_SOURCE"
    echo "grid hides favorites: $GRID_EXCLUDES_FAVORITES"
else
    echo "grid source  : not readable (not a GNOME shell, or gresource missing)"
    echo "grid hides favorites: unknown (stock GNOME shows every should_show app in the grid)"
fi

# --------------------------------------------------------------------------
# 4. Verdict
# --------------------------------------------------------------------------
SHOW=$(field SHOULD_SHOW)
echo
if [ "$SHOW" != "True" ]; then
    echo "verdict      : HIDDEN BY ITS OWN ENTRY (should_show=False) — check NoDisplay=/Hidden=/OnlyShowIn="
    exit 0
fi

if [ "$PINNED" = "yes" ] && [ "$GRID_EXCLUDES_FAVORITES" = "yes" ]; then
    echo "verdict      : BY DESIGN — pinned, and this shell's grid drops pinned apps."
    echo "               visible on: dock, search (Super), alt-tab, file manager 'Open with'"
    echo "               NOT visible in: Show Applications"
    echo "               To get a grid entry, unpin it (dock icon disappears) — it is either/or."
elif [ "$PINNED" = "yes" ]; then
    echo "verdict      : pinned; this shell does not filter favorites, so it should appear in BOTH"
    echo "               the dock and the grid — if the grid lacks it, suspect a stale ShellApp:"
    echo "               restart the shell (X11: Alt+F2 then r) and re-check."
else
    echo "verdict      : not pinned — should appear in the grid; if it does not, suspect a stale"
    echo "               ShellApp or a third-party extension filtering the grid."
fi
exit 0
