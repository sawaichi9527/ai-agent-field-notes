# fcitx5 + Rime（中州韻）+ 洋蔥方案 — Ubuntu 24.04.5 .agent 部署全記錄與流程比對

> 2026-12-26 於本機實測驗證。環境：Ubuntu 24.04.5 LTS（GNOME 46，**X11**）、
> fcitx5 5.1.7-1build3、fcitx5-rime 5.1.4-2build2、librime 1.10.0+dfsg1-2build2、
> snap firefox 162.0.2-1（rev 9387）、洋蔥方案＝Onion_Rime_Files release_20261223 之
> 「注音洋蔥plus版」。
>
> 本案例的目的是把安裝方式沉澱成 **agent 可直接執行的流程**：之後只要對 DSH/agent 說
> 「部署 fcitx5 + rime + 洋蔥」，就能照本文件走完全程，不需要人工補流程資料。

---

## 0. 結論先講

1. 「正確流程」四步驟版（安裝套件 → 設為預設框架 → 放入洋蔥方案 → 重新部署）本身完全正確，
   本次部署每一步都與之相符。
2. 但由 **agent 在無 GUI 交談的環境執行**時，有五處需要 headless 替代或決策分支
   （pkexec 權限、release zip 取代 git clone、profile 自動生成檢查、`rime_deployer` CLI 部署、
   systemd 服務取 log）——參考流程預設「有人在圖形介面前」，沒有涵蓋。見第 1 節比對表。
3. 還有一層 **隱形的第二層**：snap Firefox 的 AppArmor peer 匹配問題——參考流程完全沒提。
   不修它的話，四步全做對，Firefox 裡仍然只能打英文。詳見伴隨案例
   [`2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/`](../2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/)
   與 [playbook 0050](../../playbooks/0050-a-name-matched-policy-cannot-match-a-unique-name.md)。
4. Ubuntu 26.04.1（Wayland）版流程與 24.04（X11）有四處實質差異，**不可互抄**，見第 5 節。

---

## 1. 參考流程 vs 本次部署 — 逐步比對

### 步驟 1：安裝套件

參考流程：

```bash
sudo apt update
sudo apt purge fcitx*
sudo apt install -y fcitx5 fcitx5-config-qt fcitx5-frontend-all fcitx5-rime rime-data-bopomofo
# 洋蔥方案有使用 Lua 腳本時，補裝 librime-plugin-lua
```

本次實際執行的差異：

| 項目 | 參考流程 | 實際執行 | 原因 |
|---|---|---|---|
| 前置清理 | `apt purge fcitx*` | 先 `dpkg-query` 檢查；無舊 fcitx 殘留 → 跳過 | 參考流程寫「可能殘留」，是條件式敘述；乾淨的 24.04 只有 ibus，盲 purge 無害但無必要。**先查再清**可避免誤殺 |
| 安裝方式 | `sudo apt install` | `pkexec env DEBIAN_FRONTEND=noninteractive apt-get install -y …` | agent 工作階段的 `sudo` 需要密碼（無 tty 可輸入）；`pkexec` 會在使用者桌面彈 polkit 授權視窗。兩者等價；完全無人值守時需 pre-config 的 passwordless sudo |
| 套件清單 | 5 個套件 | 同 5 個套件，實際安裝 89 個（下載 109 MB、佔用 285 MB） | `librime-plugin-lua`（另含 charcode/octagram）由 fcitx5-rime 相依自動帶入，**不需要**額外安裝；裝完以 `dpkg -l librime-plugin-lua` 確認即可 |

實裝版本：fcitx5 5.1.7-1build3、fcitx5-rime 5.1.4-2build2、librime 1.10.0+dfsg1-2build2、
librime-plugin-lua 1.10.0+dfsg1~git20230917、rime-data-bopomofo 等、fcitx5-frontend-{gtk3,gtk4,qt5,qt6,all}。

### 步驟 2：預設框架、自動啟動、環境變數

參考流程三件事，本次全部照做：

```bash
im-config -n fcitx5                      # → ~/.xinputrc 寫入 run_im fcitx5
cp /usr/share/applications/org.fcitx.Fcitx5.desktop ~/.config/autostart/
cat << 'EOF' >> ~/.profile               # 以 grep 防重覆追加
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
EOF
# 登出再登入（或重開機）讓 session 環境生效
```

**一項強化**（来自伴隨案例 §6.1，非參考流程內容）：

- Ubuntu 的 fcitx5 5.1.7 套件**沒有打包 Logging addon**，且 XDG autostart 啟動時 stderr
  無人收集 → 改以 **systemd user service** 執行 fcitx5，日誌常駐 journal：

  ```ini
  # ~/.config/systemd/user/fcitx5.service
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
  ```

  ```bash
  systemctl --user daemon-reload
  mv ~/.config/autostart/org.fcitx.Fcitx5.desktop{,.disabled}   # 避免雙重啟動
  systemctl --user enable --now fcitx5
  ```

- **陷阱**：舊 fcitx5 實例還占著 D-Bus name 時啟動 service，新實例偵測到舊實例後
  **以 exit 0 結束**（`Restart=on-failure` 不會拉起）→ 先 `pkill -x fcitx5`（或
  `systemctl --user stop`）再 start。
- 日常看 log：`journalctl --user -u fcitx5 -f`。

重登入後驗證（本次實測通過）：

```console
$ tr '\0' '\n' < /proc/$(pgrep -o gnome-shell)/environ | grep -E 'IM_MODULE|XMODIFIERS'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
```

注意：session 是在 `im-config` 切換**之前**啟動的舊 session，環境變數不會自己更新——
必須登出再登入。實測舊 session 的 gnome-shell environ 仍是 `QT_IM_MODULE=ibus`、
`XMODIFIERS=@im=ibus`，重登入後才全部變 fcitx。

### 步驟 3：放入洋蔥方案

參考流程：`git clone` → `python3 sort_rime_file.py` → 把方案資料夹 cp 進
`~/.local/share/fcitx5/rime/` → 在 fcitx5-config-qt 加入 Rime。

本次實際執行：

| 項目 | 參考流程 | 實際執行 | 原因 |
|---|---|---|---|
| 取得方案 | git clone（repo 約 1.1 GB）+ sort 腳本 | 直接下載 release zip：`Onion_Rime_Files_20261223.zip`（238 MB，tag `release_20261223`） | release zip 已由作者**預先按方案分好資料夹**（`洋蔥電腦RIME方案_20261222/注音洋蔥plus版_20261222/…`），免 clone、免 Python。要換其他方案（純注音/雙拼/mixin/地球拼音）改資料夹名即可 |
| opencc 處理 | 「已有 opencc 資料夹時勿整個覆蓋，移動裡面文件過去」 | plus 資料夹自帶 `opencc/`，用戶目錄全新 → `cp -a` 直接復原，無覆蓋問題 | 若用戶目錄有舊方案殘留的 `opencc/`，才需要 mer化（移檔不覆蓋外層） |
| 加入 Rime 輸入法 | fcitx5-config-qt GUI 手動加入（取消「僅顯示目前語言」） | fcitx5 第一次啟動後 `~/.config/fcitx5/profile` **已自動包含 rime**（`DefaultIM=rime`） | 裝完先 `cat ~/.config/fcitx5/profile` 檢查；確定沒有才走 GUI 加入。本次實測機器上 fcitx5 首啟即自動帶入 rime |

實際指令：

```bash
mkdir -p ~/.local/share/fcitx5/rime
curl -sL -o /tmp/Onion_Rime_Files_20261223.zip \
  "https://github.com/oniondelta/Onion_Rime_Files/releases/download/release_20261223/Onion_Rime_Files_20261223.zip"
unzip -q Onion_Rime_Files_20261223.zip -d staged/
cp -a "staged/洋蔥電腦RIME方案_20261222/注音洋蔥plus版_20261222/." ~/.local/share/fcitx5/rime/
# plus 版 215 個檔案（含 opencc/、rime.lua、15 個主方案的 schema/dict）
```

### 步驟 4：重新部署與排錯

參考流程：托盤選單或設定介面按 Rime「Deploy」；某些視窗切不出輸入法時跑 `fcitx5-diagnose`。

本次以 headless 等價指令部署：

```bash
rime_deployer --build ~/.local/share/fcitx5/rime /usr/share/rime-data ~/.local/share/fcitx5/rime/build
```

- **位置參數是陷阱**：用法為 `--build [user_data_dir] [shared_data_dir] [staging_dir]`。
  順序下錯會產生**看似真實的錯誤**（`symbols` not loadable、`luna_pinyin failed` 之類）——
  先裸跑 `rime_deployer` 讀它自己的 usage 再下指令（詳見伴隨案例 §6.2）。
- plus 版含 15 個子方案，編譯約 4–5 分鐘。本次實測：build 目錄 58 個檔案、15 個
  schema 全部編譯、零錯誤，`build/default.yaml` 的 schema_list 以 `bopomo_onionplus` 為首。
- 等價觸管方式：`fcitx5-remote -r`（26.04 筆記也用這個）或托盤 Deploy。
- 部署完成後**重啟 fcitx5 service**，讓 rime addon 載入新 build
  （本次：`systemctl --user restart fcitx5`，log 出現 `Loaded addon rime`）。
- 排錯：`fcitx5-diagnose` 仍是第一工具；本次未用到，替代驗證鏈＝
  `journalctl --user -u fcitx5`（確認 `Loaded addon rime`）＋ `fcitx5-remote`＋
  環境變數檢查＋端對端打字。

### 隱形第二層：snap Firefox（參考流程完全沒提）

四步全對之後，snap Firefox 仍然只能打英文。根因、修法、四個陷阱
（更新後重跑、備份檔位置、客户端不自愈、file-relaxed-but-kernel-stale）
全部記錄在伴隨案例：

- [`cases/2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/`](../2026-12-26-snap-firefox-fcitx5-apparmor-peer-name/)
- [playbook 0050 — a name-matched policy cannot match a unique name](../../playbooks/0050-a-name-matched-policy-cannot-match-a-unique-name.md)

本案例附上的 [`fix-snap-firefox-fcitx.sh`](fix-snap-firefox-fcitx.sh) 是冪等修正腳本
（2026-12-26 p53vm01 實測後更新：逐條規則先 grep 再 sed、`as_root` 自動切換
sudo/pkexec、**無條件重載 kernel 政策**）：

```bash
# 核心邏輯（腳本內容）：
PROFILE=/var/lib/snapd/apparmor/profiles/snap.firefox.firefox
BACKUP=/var/backups/snap.firefox.firefox.bak-pre-fcitx-fix   # 備份放在 profiles 目錄「外面」
[ -f "$BACKUP" ] || as_root cp "$PROFILE" "$BACKUP"
# 逐條規則：檔內還有 name 匹配才 sed（as_root 提權）
grep -q 'peer=(name=org\.freedesktop\.portal\.Fcitx)' "$PROFILE" && \
  as_root sed -i 's/peer=(name=org\.freedesktop\.portal\.Fcitx)/peer=(label=unconfined)/' "$PROFILE"
grep -q 'peer=(name=org\.freedesktop\.portal\.IBus)' "$PROFILE" && \
  as_root sed -i 's/peer=(name=org\.freedesktop\.portal\.IBus)/peer=(label=unconfined)/' "$PROFILE"
# 無條件重載：檔案狀態無法判斷 kernel 政策是否滞後，重載才能收斂
as_root apparmor_parser -r "$PROFILE"
# 然后完全結束 Firefox 再重開
```

四个必記陷阱：

1. profile 由 snapd 在 **firefox 每次更新時重新產生** → 更新後重跑腳本。
2. **備份檔不要放在 profiles 目錄內**：snapd 開機時載入該目錄「所有」檔案，未放寬的
   備份檔（profile 名稱在檔內不在檔名）會盖掉 patch → 備份放 `/var/backups/`。
3. **修完政策要完全重啟 Firefox**：其 libFcitx5GClient 失败後不會自行重試。
4. **檔案放寬 ≠ kernel 收斂**（p53vm01 實測，2026-12-26）：開機時 snapd 的載入順序
   （或未放寬備份盖掉 patch）會造成「磁盤上的 profile 已是放寬版、kernel 仍 enforcement
   舊政策」的間隙狀態——单靠檔案狀態檢查無法判斷收斂。因此修正腳本**無條件執行
   `apparmor_parser -r`**，不以檔案比對決定是否重載；本機 2026-12-26 重跑實測輸出
   「profile file already relaxed (kernel reload still performed)」＋重載成功。

另：驗證「log 裡沒有 DENIED」前先確認 kernel 沒有
`kauditd_printk_skb: N callbacks suppressed`（audit 限流會吞掉 DENIED，造成假陰性）。

---

## 2. Agent 一鍵部署

- [`deploy-fcitx5-rime-onion.sh`](deploy-fcitx5-rime-onion.sh) — 冪等，依序完成
  步驟 1–4（套件→im-config→環境變數→systemd 服務→release zip→復原→`rime_deployer`
  建置→驗證輸出）。sudo/pkexec/root 自動切換。
- [`fix-snap-firefox-fcitx.sh`](fix-snap-firefox-fcitx.sh) — snap Firefox AppArmor 修正
  （firefox snap 更新後需重跑）。

直接對 agent 下達：

> 照 `cases/2026-12-26-fcitx5-rime-onion-deploy-ubuntu-2404/write-up.md` 在本機部署
> fcitx5 + rime + 洋蔥 plus，完成後跑第 3 節驗證清單並報告每一層結果。

---

## 3. 驗證清單（本次實測全數通過）

| 層 | 檢查 | 預期 |
|---|---|---|
| session 環境 | `tr '\0' '\n' < /proc/$(pgrep -o gnome-shell)/environ \| grep -E 'IM_MODULE\|XMODIFIERS'` | 三項全部 `fcitx`（需重登入後才生效） |
| 服務 | `systemctl --user status fcitx5` | `active (running)`，且重登入後自動啟動 |
| 引擎 | `journalctl --user -u fcitx5 \| grep 'Loaded addon rime'` | 有一行 |
| 部署產物 | `ls ~/.local/share/fcitx5/rime/build \| wc -l` | plus 版約 58 |
| 方案清單 | `grep -c 'schema:' ~/.local/share/fcitx5/rime/build/default.yaml` | 14（plus 版，註解掉 2 個） |
| snap im module | `grep fcitx ~/snap/firefox/common/.cache/immodules/immodules.cache` | 有 `im-fcitx5.so` |
| AppArmor | `journalctl -k -b \| grep 'apparmor="DENIED"'`（先確認 kauditd 沒 suppressed） | 無 firefox 的 inputmethod/fcitx/ibus 拒绝 |
| 端對端 | Firefox 或原生 app 輸入框打注音 | 出選字、可選中文 |
| 排錯 | `fcitx5-diagnose` | 有問題時的第一工具 |

---

## 4. 已知限制

- **librime 版本**：洋蔥 release note 寫「使用舊版需置換 Oct 14, 2024 之後的 librime
  核心才能全功能運作」；Ubuntu 24.04 套件庫只有 librime 1.10.0（2023 年基準）。
  本次實測：部署零錯誤、注音輸入正常（伴隨案例也在同版本組合上驗證過端對端可用）。
  若某些 lua 擴充功能異常，這是瓶颈；洋蔥 release 的「主程式」資料夹只有
  Windows/macOS 預build，Linux 要新核心需自行編譯或等套件庫更新。
- fcitx5 log 的 `portalsettingmonitor … NotFound` 為無害訊息。
- `~/.local/share/fcitx5/rime/sync/` 的同步快照會隨使用增長（伴隨案例見過 155 MB），
  確認不需備份可删。

---

## 5. Ubuntu 26.04.1（Wayland）版本比對 — 不可互抄

以下根據 26.04.1（GNOME 50，Wayland，Strix Halo 平台）的部署筆記整理：

| 項目 | 24.04.5（本案例，X11） | 26.04.1（Wayland） |
|---|---|---|
| 環境變數注入 | `~/.profile` 三個 export，實測足夠 | `~/.config/environment.d/fcitx5.conf` 由 systemd --user 載入，**早於** gnome-session 的環境快照初始化，且 GNOME 會覆蓋 `GTK_IM_MODULE`（診斷顯示 wayland）→ 採「雙重保險」：environment.d（供 systemd 服務）＋ `~/.profile` 至少 `export XMODIFIERS=@im=fcitx`；另加 `SDL_IM_MODULE`、`GLFW_IM_MODULE`、`QT_IM_MODULES="fcitx;wayland;ibus"` |
| ibus 衝突 | 與 ibus 共存即可，fcitx5 的 ibusfrontend addon handles | `systemctl --user mask ibus.service` + `mask org.freedesktop.IBus.session.GNOME.service`；`gsettings set org.gnome.desktop.input-sources per-window false`；清空 `switch-input-source(-backward)` 熱鍵避免 GNOME 攔截 |
| 前端套件 | `fcitx5-frontend-all` 後設套件 | 分別裝 `fcitx5-frontend-gtk2/gtk3/gtk4`、`qt5/qt6` + `im-config` |
| 自動啟動 | 本案例用 systemd user service（取 log 的好處） | copy desktop entry 到 autostart 並確認 `X-GNOME-Autostart-enabled=true`；Wayland 下 fcitx5 以 IBus D-Bus 協定與合成器溝通 |
| 選字窗位置 | 正常 | 裝 GNOME 擴充 **Kimpanel**（Input Method Panel，作者 csslayer）後登出再登入 |
| 洋蔥方案取得 | release zip（預先分好方案） | `git clone` + `python3 sort_rime_file.py`，再 cp `電腦RIME方案_<date>/注音洋蔥plus版_<date>/*`（筆記標 plus 為 ☆☆☆推薦☆☆☆） |
| 部署 | `rime_deployer --build` CLI / 托盤 | 托盤 Deploy 或 `fcitx5-remote -r`，等 5–15 秒，再重新登入 |
| 切換 | Ctrl+Space 切中文；Ctrl+\` / F4 開方案選單 | 同左；改 Super+Space 需先清掉 GNOME 自己的「切換至下一個輸入來源」bindng |
| 診斷 | journal + 環境變數檢查 | `fcitx5-diagnose`；注意 `systemctl --user show-environment` ≠ app 環境；診斷報告若 `DISPLAY`/`WAYLAND_DISPLAY` 是空的，代表在 TTY 而非 session 內執行 |
| 實務原則 | 壞了才修 | 「能動就不要去修它」：日常無障礙就不要再堆疊設定層 |

---

## 6. 可迁移的教訓

1. **參考流程的每一層都會獨立且靜默地失败**（session 環境、daemon、scheme 部署、snap
   政策）——驗證清單要逐層驗證，端對端打字是最終裁判。同構於
   [playbook 0031](../../playbooks/0031-a-passing-validator-is-not-a-rendered-page.md)：
   「設定正確」≠「路徑通」。
2. **GUI 動作的 headless 替代不是換指令那麼簡單**：托盤 Deploy → `rime_deployer --build`，
   其位置參數本身就是陷阱；GUI「加入輸入法」→ 先檢查 profile 是否已自動生成。
3. **agent 的權限升級路徑與人不同**：sudo（要密碼、無 tty）→ pkexec（桌面 polkit 視窗）→
   passwordless；腳本應三者自動切換，不要寫死 `sudo`。
4. **「log 裡沒有 DENIED」可能是假陰性**：先查 kauditd rate-limit（`callbacks suppressed`）。
5. **備份檔的位置是修正的一部分**：備份放在 patch 同目錄＝開機時盖掉 patch。
6. **「檔案狀態收斂」≠「kernel 收斂」**：磁盘上的 policy 檔案比對只能證明寫入成功；
   kernel enforcement 可能滞後（開機載入順序、備份盖掉、他人未重載）。冪等修正的收斂
   條件必須是「**無條件重載＋重載後驗證**」，不是「檔案比對通過就跳過」。