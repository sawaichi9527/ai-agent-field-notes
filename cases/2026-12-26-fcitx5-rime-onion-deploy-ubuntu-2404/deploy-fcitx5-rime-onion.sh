#!/usr/bin/env bash
# Deploy fcitx5 + fcitx5-rime + the Onion (洋蔥) "注音 plus" scheme on Ubuntu 24.04.
# Idempotent: every step checks its target first; safe to re-run.
#
# Source of truth: cases/2026-12-26-fcitx5-rime-onion-deploy-ubuntu-2404/write-up.md
# in sawaichi9527/ai-agent-field-notes. Companion case (snap Firefox AppArmor layer):
# cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/ — run
# fix-snap-firefox-fcitx.sh (same directory) for that layer; re-run it after every
# firefox snap refresh.
#
# Usage:
#   ./deploy-fcitx5-rime-onion.sh                          # as a normal user
#   SCHEME=注音洋蔥純注音版_20261222 ./deploy-fcitx5-rime-onion.sh   # another scheme folder
#
# Privilege handling: the apt step elevates via passwordless sudo when available,
# otherwise pkexec (raises the user's desktop polkit dialog). Running as root skips
# elevation. Do not hard-code `sudo` in agent sessions — it wants a password with no tty.
#
# After the script: log out and back in (the session environment only refreshes at
# login), and fully quit/reopen any running snap Firefox (its libFcitx5GClient does
# not retry a failed input context on its own).
set -euo pipefail

ONION_RELEASE_TAG="release_20261223"
ONION_ZIP="Onion_Rime_Files_20261223.zip"
ONION_URL="https://github.com/oniondelta/Onion_Rime_Files/releases/download/${ONION_RELEASE_TAG}/${ONION_ZIP}"
SCHEME="${SCHEME:-注音洋蔥plus版_20261222}"

RIME_USER_DIR="${HOME}/.local/share/fcitx5/rime"
WORKDIR="${TMPDIR:-/tmp}/onion-rime-deploy"
UNIT_DIR="${HOME}/.config/systemd/user"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    env DEBIAN_FRONTEND=noninteractive "$@"
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo env DEBIAN_FRONTEND=noninteractive "$@"
  else
    pkexec env DEBIAN_FRONTEND=noninteractive "$@"
  fi
}

# --- 0. prerequisites -------------------------------------------------------
command -v unzip >/dev/null 2>&1 || as_root apt-get install -y unzip
command -v curl  >/dev/null 2>&1 || as_root apt-get install -y curl

# --- 1. packages ------------------------------------------------------------
# Pre-check instead of a blind `apt purge fcitx*`: purge only legacy (non-fcitx5)
# packages that are actually installed.
if dpkg-query -W -f='${Package} ${Status}\n' 2>/dev/null \
    | awk '$4=="installed" && $1 ~ /^fcitx/ && $1 !~ /^fcitx5/ {found=1} END{exit !found}'; then
  echo ">> legacy fcitx packages present — purging"
  as_root apt-get purge -y $(dpkg-query -W -f='${Package} ${Status}\n' 2>/dev/null \
    | awk '$4=="installed" && $1 ~ /^fcitx/ && $1 !~ /^fcitx5/ {print $1}')
fi
as_root apt-get install -y \
  fcitx5 fcitx5-config-qt fcitx5-frontend-all fcitx5-rime rime-data-bopomofo
# The plus scheme uses lua; the plugin normally arrives with fcitx5-rime. Verify:
dpkg-query -W -f='${Status}' librime-plugin-lua 2>/dev/null | grep -q "^install ok installed" \
  || as_root apt-get install -y librime-plugin-lua

# --- 2. default framework + session environment ------------------------------
im-config -n fcitx5

if ! grep -q 'GTK_IM_MODULE=fcitx' "${HOME}/.profile" 2>/dev/null; then
  echo ">> appending IM environment variables to ~/.profile"
  cat <<'EOF' >> "${HOME}/.profile"
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
EOF
fi

# --- 3. fcitx5 as a systemd user service (persistent journal logs) -----------
# Ubuntu's fcitx5 ships no Logging addon; under plain XDG autostart nobody collects
# stderr. Type=dbus + BusName makes `journalctl --user -u fcitx5 -f` useful.
mkdir -p "${UNIT_DIR}"
cat > "${UNIT_DIR}/fcitx5.service" <<'EOF'
[Unit]
Description=Fcitx5 input method framework
PartOf=graphical-session.target
After=graphical-session.target

[Service]
Type=dbus
BusName=org.fcitx.Fcitx5
ExecStart=/usr/bin/fcitx5 --verbose default=4
Restart=on-failure

[Install]
WantedBy=graphical-session.target
EOF
# The service replaces the XDG autostart entry — disable the copy if present.
if [ -f "${HOME}/.config/autostart/org.fcitx.Fcitx5.desktop" ]; then
  mv "${HOME}/.config/autostart/org.fcitx.Fcitx5.desktop" \
     "${HOME}/.config/autostart/org.fcitx.Fcitx5.desktop.disabled"
fi
systemctl --user daemon-reload
# Trap: a stale instance holds the D-Bus name; a new instance then exits 0 and
# Restart=on-failure will not bring it back. Stop/kill first, then start.
if systemctl --user is-active --quiet fcitx5; then
  systemctl --user stop fcitx5 || true
elif pgrep -x fcitx5 >/dev/null 2>&1; then
  pkill -x fcitx5 || true
  sleep 2
fi
systemctl --user enable --now fcitx5

# --- 4. Onion scheme files ----------------------------------------------------
mkdir -p "${RIME_USER_DIR}" "${WORKDIR}"
if [ ! -f "${WORKDIR}/${ONION_ZIP}" ]; then
  echo ">> downloading ${ONION_ZIP} (238 MB)"
  curl -sL -o "${WORKDIR}/${ONION_ZIP}.part" "${ONION_URL}"
  mv "${WORKDIR}/${ONION_ZIP}.part" "${WORKDIR}/${ONION_ZIP}"
fi
if [ ! -d "${WORKDIR}/extracted" ]; then
  unzip -q "${WORKDIR}/${ONION_ZIP}" -d "${WORKDIR}/extracted"
fi
TOP="$(find "${WORKDIR}/extracted" -mindepth 1 -maxdepth 1 -type d | head -1)"
SRC="${TOP}/${SCHEME}"
[ -d "${SRC}" ] || { echo "scheme folder not found: ${SRC}"; ls "${TOP}"; exit 1; }
# The plus folder ships its own opencc/; a fresh user dir needs no merge. If an old
# scheme left an opencc/ behind, merge its files instead of replacing the folder.
if [ -d "${RIME_USER_DIR}/opencc" ] && [ ! -d "${SRC}/opencc" ]; then
  echo "WARNING: ${RIME_USER_DIR}/opencc exists but scheme ${SCHEME} has none — review before deploying"
fi
cp -a "${SRC}/." "${RIME_USER_DIR}/"

# --- 5. redeploy (headless equivalent of the tray "Deploy" button) -----------
# Positional order matters: user_data_dir shared_data_dir staging_dir. A wrong
# order produces convincing fake errors ("symbols not loadable", "luna_pinyin
# failed") — run `rime_deployer` bare first and read its usage if anything looks off.
# The plus scheme compiles 15 schemas: expect ~4-5 minutes.
rime_deployer --build "${RIME_USER_DIR}" /usr/share/rime-data "${RIME_USER_DIR}/build"

# Restart so the rime addon loads the fresh build.
systemctl --user restart fcitx5
sleep 3

# --- 6. verify -----------------------------------------------------------------
echo "--- verification ---"
systemctl --user is-active fcitx5 || true
echo "rime addon loaded: $(journalctl --user -u fcitx5 --no-pager -n 500 2>/dev/null | grep -c 'Loaded addon rime' || true)"
echo "build files:       $(ls "${RIME_USER_DIR}/build" 2>/dev/null | wc -l)"
echo "schema_list head:  $(grep -m1 'schema:' "${RIME_USER_DIR}/build/default.yaml" 2>/dev/null || true)"
echo
echo "Next steps (manual):"
echo "  1. Log out and back in — the session environment refreshes only at login."
echo "  2. Fully quit and reopen any running snap Firefox."
echo "  3. Type bopomofo in any app; switch schemes with Ctrl+\` or F4."
echo "  4. For snap Firefox, run fix-snap-firefox-fcitx.sh (re-run after firefox updates)."