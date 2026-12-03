#!/usr/bin/env bash
# STATUS : proven
# PLATFORM: linux
# NEEDS  : python3 (template rendering); optional desktop-file-validate, update-desktop-database, notify-send
# ANSWERS: (not a probe — this is the only tool here that WRITES) is the installed .desktop entry still
#          exactly the content I specified, and if an integration tool deleted or rewrote it, put it back.
#          Idempotent by construction, so it is safe as a systemd user path-unit target.
# SIDE EFFECTS: writes ${XDG_DATA_HOME:-~/.local/share}/applications/<id>, keeps a timestamped backup under
#               ${XDG_STATE_HOME:-~/.local/state}/<id>-guard/backups/, and runs update-desktop-database on
#               repair. It never starts, stops or modifies the application itself.
# USED BY: playbooks/0028-missing-menu-entry-is-a-surface-question.md,
#          cases/2026-12-03-appimage-pinned-app-missing-from-grid/,
#          cases/2026-11-02-appimage-dock-gear-linux/
#
# Usage:
#   guard-desktop-entry.sh --id <desktop-id> --template <file> [--require <path>]
#                          [--notify <text>] [--check | --apply]
#
#   --id        entry basename to maintain, e.g. "my-app.desktop"
#   --template  file holding the desired entry. Placeholders expanded at render time:
#                 ${HOME}          the user's home directory
#                 ${KEEP:SomeKey}  the value of SomeKey in the *currently installed* entry
#                                  (a line with no such key in the installed copy is dropped)
#   --require   optional path the entry is only meaningful with (e.g. the AppImage / binary). If it is
#               absent the tool exits 0 without writing, so uninstalling an app cannot leave a
#               resurrected launcher. If present but not executable, --apply restores +x (self-updaters
#               occasionally drop it).
#   --notify    optional text for notify-send when the entry had to be re-created
#   --check     default; print a unified diff and exit 1 when the installed copy differs
#   --apply     install the template when it differs
#
# Exit code:
#   0 = already correct, repaired, or skipped because --require was missing
#   1 = --check found a difference (nothing written)
#   2 = usage or environment error
#
# Why this exists: a generator (Gear Lever, AppImageLauncher, appimaged) owns the entry and rebuilds it
# from the app's own bundle on every re-integration, which silently reverts hand fixes such as
# StartupWMClass= and Icon=. A repair script alone loses that race; a path unit that re-runs an
# idempotent installer does not. Keep the *entry content* in a template, not in this script.

set -u

usage() { sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'; }

ID=""
TEMPLATE=""
REQUIRE=""
NOTIFY=""
MODE="check"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --id)       ID="${2:-}"; shift 2 ;;
        --template) TEMPLATE="${2:-}"; shift 2 ;;
        --require)  REQUIRE="${2:-}"; shift 2 ;;
        --notify)   NOTIFY="${2:-}"; shift 2 ;;
        --check)    MODE="check"; shift ;;
        --apply)    MODE="apply"; shift ;;
        -h|--help)  usage; exit 0 ;;
        *)          echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[ -n "$ID" ] && [ -n "$TEMPLATE" ] || { usage >&2; exit 2; }
case "$ID" in */*|"") echo "ERROR: --id must be a basename, got: $ID" >&2; exit 2 ;; esac
[ -r "$TEMPLATE" ] || { echo "ERROR: template not readable: $TEMPLATE" >&2; exit 2; }
command -v python3 >/dev/null || { echo "ERROR: python3 missing" >&2; exit 2; }

APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DEST="$APPS_DIR/$ID"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/$ID-guard"

log() {
    mkdir -p "$STATE_DIR"
    printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$STATE_DIR/guard.log"
}

if [ -n "$REQUIRE" ] && [ ! -e "$REQUIRE" ]; then
    echo "SKIP: $REQUIRE does not exist right now (transient re-import, or the app was removed)"
    [ "$MODE" = "apply" ] && log "skip: $REQUIRE missing"
    exit 0
fi

if [ -n "$REQUIRE" ] && [ ! -x "$REQUIRE" ]; then
    echo "WARN: $REQUIRE is not executable; restoring +x"
    [ "$MODE" = "apply" ] && chmod +x "$REQUIRE"
fi

DESIRED=$(python3 - "$TEMPLATE" "$DEST" <<'PY'
import os, re, sys
tpl_path, dest = sys.argv[1], sys.argv[2]
cur = ""
if os.path.exists(dest):
    with open(dest, encoding="utf-8", errors="replace") as f:
        cur = f.read()

keys = {}
for line in cur.splitlines():
    if line.startswith("["):
        continue
    if "=" in line:
        k, v = line.split("=", 1)
        keys[k.strip()] = v

out = []
with open(tpl_path, encoding="utf-8", errors="replace") as f:
    for line in f.read().splitlines():
        m = re.search(r"\$\{KEEP:([^}]+)\}", line)
        if m:
            k = m.group(1)
            if k not in keys:
                continue
            line = line.replace(m.group(0), keys[k])
        out.append(line.replace("${HOME}", os.path.expanduser("~")))
print("\n".join(out))
PY
) || { echo "ERROR: template rendering failed" >&2; exit 2; }

CURRENT=""
MISSING=0
if [ -f "$DEST" ]; then
    CURRENT=$(cat "$DEST")
else
    MISSING=1
fi

if [ "$DESIRED" = "$CURRENT" ]; then
    echo "OK: $DEST already matches the template"
    [ "$MODE" = "apply" ] && log "no change needed"
    exit 0
fi

if [ "$MODE" = "check" ]; then
    TMPC=$(mktemp)
    TMPD=$(mktemp)
    printf '%s\n' "$CURRENT" >"$TMPC"
    printf '%s\n' "$DESIRED" >"$TMPD"
    if command -v diff >/dev/null; then
        diff -u "$TMPC" "$TMPD" || true
    else
        echo "--- installed"; cat "$TMPC"
        echo "--- template";  cat "$TMPD"
    fi
    rm -f "$TMPC" "$TMPD"
    echo "(check only; rerun with --apply)"
    exit 1
fi

mkdir -p "$STATE_DIR/backups" "$APPS_DIR"
if [ -f "$DEST" ]; then
    cp -p "$DEST" "$STATE_DIR/backups/$ID.$(date +%Y%m%d-%H%M%S)"
fi

TMP=$(mktemp)
printf '%s\n' "$DESIRED" >"$TMP"
install -m 0644 "$TMP" "$DEST"
rm -f "$TMP"

update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
log "entry repaired (missing=${MISSING}): $DEST"
echo "APPLIED: $DEST"

if command -v desktop-file-validate >/dev/null; then
    desktop-file-validate "$DEST" && echo "desktop-file-validate: OK"
fi

if [ "$MISSING" = "1" ] && [ -n "$NOTIFY" ] && command -v notify-send >/dev/null; then
    notify-send -a "$ID" "Launcher re-created" "$NOTIFY" >/dev/null 2>&1 || true
fi

exit 0
