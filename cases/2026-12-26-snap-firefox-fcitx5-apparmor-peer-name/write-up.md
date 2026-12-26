# Snap Firefox（core26 runtime）只能用 fcitx5 打英文——AppArmor peer 名字匹配對不上 unique name

> 2026-12-26 於本機實測驗證。環境：Ubuntu 24.04 LTS（GNOME 46，**X11**）、
> fcitx5 5.1.7-1build3 + fcitx5-rime（洋蔥注音 plus 設定組）、librime 1.10.0、
> firefox snap 162.0.2-1（rev 9387，base: core26 + gnome-core26 runtime）、snapd 2.78+ubuntu24.04。

---

## 0. 先講結論

**兩層問題疊加，只修第一層仍然只有英文：**

1. **Session 環境變數是舊的**（必要但不充分）：登入 session 早於 `im-config` 切到 fcitx5，
   snap 內程序帶的是 `XMODIFIERS=@im=ibus`、無 `GTK_IM_MODULE`。重開機後才正確。
2. **AppArmor peer 匹配機制的根本衝突**（真正的兇手）：fcitx5 的 GTK im module 用 D-Bus
   **unique name**（如 `:1.79`）通訊，snapd 產生的 profile 卻用 `peer=(name=...)` 匹配
   well-known name——永遠匹配不到，全部拒绝。這是 2026-11 起延燒的已知上游問題，
   官方修正尚未進入本機 snapd 版本。

修法：把生成的 profile 中 `peer=(name=org.freedesktop.portal.Fcitx)` 放寬成
`peer=(label=unconfined)`，`apparmor_parser -r` 重載。**Firefox snap 每次更新會重新產生
profile，更新後要重做。**

---

## 1. 症狀與第一線線索

`journalctl` 中 firefox 反覆出現：

```
Create input context failed: GDBus.Error:org.freedesktop.DBus.Error.AccessDenied:
An AppArmor policy prevents this sender from sending this message to this recipient;
interface="org.freedesktop.IBus" member="CreateInputContext"
destination="org.freedesktop.IBus" (pid=8392 comm="/usr/bin/fcitx5" label="unconfined")
```

注意：目的地是 **fcitx5 自己**（它載入了 IBus Frontend addon，實作 `org.freedesktop.IBus`
服務）。AppArmor 挡的是 snap.firefox → host fcitx5 的 session bus 呼叫。

## 2. 環境層（先修，但不是兇手）

- 執行中 firefox 的 `/proc/<pid>/environ`：`XMODIFIERS=@im=ibus`、無 `GTK_IM_MODULE`。
- `~/.xinputrc` 已是 `run_im fcitx5`（22:01 設定），但 session 21:40 就啟動了——舊環境。
- 重開機後：`GTK_IM_MODULE=fcitx`、`XMODIFIERS=@im=fcitx`、`QT_IM_MODULE=fcitx` 都正確，
  snap 的 immodules cache 也註冊了 runtime 內的 `im-fcitx5.so`。
- **但 Firefox 仍然只有英文。** 環境層修復只改變了「走哪條 dbus 路徑」，沒有解決匹配問題。

## 3. 關鍵證據：DENIED 行裡的 peer_pid 與 unique name

重開機後改用 fcitx 路徑，kernel log 出現新的 DENIED：

```
dbus-daemon[1603]: apparmor="DENIED" operation="dbus_method_call" bus="session"
  path="/org/freedesktop/portal/inputmethod"
  interface="org.fcitx.Fcitx.InputMethod1" member="Version" mask="send"
  name=":1.79"                      ← peer 是 unique name
  pid=3261 label="snap.firefox.firefox"
  peer_pid=2552 peer_label="unconfined"   ← 2552 = host fcitx5
```

對照 profile（`/var/lib/snapd/apparmor/profiles/snap.firefox.firefox`，snapd 自動產生）：

```
dbus (send)
      bus=session
      path=/{,org/freedesktop/portal/}inputmethod
      interface=org.fcitx.Fcitx.InputMethod1
      member={CreateInputContext,Version}
      peer=(name=org.freedesktop.portal.Fcitx),   ← 名字匹配，對不上 ":1.79"
```

`peer=(name=...)` 要求 peer 註冊的是該 well-known name；fcitx5-gtk 的 im module 以
unique name 發訊息 → 匹配失敗 → 拒绝。**路徑、介面、方法都對，唯獨 peer 識別機制的
假設錯誤。**

## 4. 這是上游已知問題（不要自己发明輪子）

| 來源 | 內容 |
|---|---|
| [ubuntu/gnome-sdk#390](https://github.com/ubuntu/gnome-sdk/issues/390) | core26 runtime 改用 fcitx5-frontend-gtk3 後，GTK3 snap 在 Ubuntu 24.04 全面失效；Firefox 160 起災情確立 |
| [Launchpad snapd #2173942](https://bugs.launchpad.net/ubuntu/+source/snapd/+bug/2173942) | 同一問題；回報者驗證了本文件使用的 profile 放寬 workaround |
| [Mozilla Bug 2091924](https://bugzilla.mozilla.org/show_bug.cgi?id=2091924) | snap latest/stable 更新中斷 IME；`snap revert` 可 temporarily 恢復 |
| [fcitx/fcitx5-gtk#47](https://github.com/fcitx/fcitx5-gtk/pull/47) | client 端修正：改用 well-known name 通訊（2026-11-18 merged） |
| [canonical/snapd#17979](https://github.com/canonical/snapd/pull/17979) | policy 端修正：放寬為 `label=unconfined`（當時尚未 merge 進 2.78） |

本機 snapd 2.78+ubuntu24.04 的 profile 仍是名字匹配 → workaround 必要。

## 5. 修法（workaround，可重複執行）

```bash
PROFILE=/var/lib/snapd/apparmor/profiles/snap.firefox.firefox
cp -n "$PROFILE" "${PROFILE}.bak-pre-fcitx-fix"
sed -i 's/peer=(name=org\.freedesktop\.portal\.Fcitx)/peer=(label=unconfined)/' "$PROFILE"
# IBus portal 規則有同樣的潛在問題，一併放寬：
sed -i 's/peer=(name=org\.freedesktop\.portal\.IBus)/peer=(label=unconfined)/' "$PROFILE"
apparmor_parser -r "$PROFILE"
```

然後**完全結束 Firefox 再重開**（確認程序死光）。實測：中文輸入恢復正常，
`journalctl -k -b | grep 'apparmor="DENIED"'` 不再有 firefox 的 dbus 拒绝。

注意：
- profile 由 snapd 在 firefox 更新時重新產生 → **更新後重跑**。
- 等 snapd 納入官方修正後可還原：`cp ${PROFILE}.bak-pre-fcitx-fix $PROFILE` 或直接等
  下一次 refresh 覆蓋。

## 6. 順手處理的其他問題（同一台機器）

### 6.1 fcitx5 沒有持久化 log

- Ubuntu 的 fcitx5 5.1.7 套件**沒有打包 Logging addon**（無 `liblogging.so`/`logging.conf`），
  且 fcitx5 由 XDG autostart 啟動時 stderr 無收集者。
- 解法：systemd user service（`~/.config/systemd/user/fcitx5.service`）：

  ```ini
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

- 停用 autostart（改名 `.disabled`）、`systemctl --user enable --now fcitx5`。
- 陷阱：舊實例還占著 D-Bus name 時啟動新 service，新實例會偵測到舊實例後**以 exit 0
  結束**（`Restart=on-failure` 不會拉起）→ 先 kill 舊實例再 start。
- 日常：`journalctl --user -u fcitx5 -f`。

### 6.2 rime_deployer 的位置參數陷阱

用法是 `rime_deployer --build [user_data_dir] [shared_data_dir] [staging_dir]`。
參數順序下錯時會產生**看似真實的錯誤**：

```
E config_compiler.cc:428] resource could not be loaded: symbols
E dict_compiler.cc:115] neither luna_pinyin.dict.yaml nor luna_pinyin.table.bin exists.
E deployment_tasks.cc:374] dictionary 'luna_pinyin' failed to compile.
```

带正確參數 `rime_deployer --build . /usr/share/rime-data build` 重跑 → 零錯誤。
**教訓：probe 工具先讀它自己的 usage；「部署失敗」可能是指令打錯。**

### 6.3 殘留清理

- `~/.local/share/fcitx5/rime/sync/<uuid>/`：同步快照整份（155MB），確認不需備份後刪除。
- `trash/cangjie5.schema.yaml`：使用者版倉頡被移進 trash，但 `default.custom.yaml` 仍列
  cangjie5 → 部署 fallback 到 `/usr/share/rime-data/cangjie5.schema.yaml`，功能正常但
  自訂版不在；要留要刪是個人決定。

## 7. 驗證清單

| 檢查 | 指令 | 預期 |
|---|---|---|
| 環境層 | `tr '\0' '\n' < /proc/$(pgrep -o firefox)/environ \| grep -E 'IM_MODULE\|XMODIFIERS'` | 全部 `fcitx` |
| im module 註冊 | `grep fcitx ~/snap/firefox/common/.cache/immodules/immodules.cache` | 有 `im-fcitx5.so` |
| policy 層 | `journalctl -k -b \| grep 'apparmor="DENIED"'` | 無 firefox dbus 拒绝 |
| 端對端 | Firefox 輸入框打注音選字 | 出中文 |

## 8. 可迁移的教訓

1. **「名字匹配」的原則對「unique name」的 peer 必然失效。** 任何 AppArmor dbus 規則、
   防火牆、ACL 用 well-known name 识别 peer 時，都要驗證 peer 實際註冊的名稱
   （`busctl --user list` / DENIED 行的 `peer_pid=`），不要相信 policy 檔的假設。
2. **環境變數修好 ≠ 路徑通。** 兩層各自會靜默失败；驗證端對端產物，不要只驗證設定。
3. **DENIED 行要讀 `peer_pid=` 並 map 回實際服務**，而不是只讀 name/label。
4. **上游已知問題先查 issue tracker**（gnome-sdk / Launchpad / Mozilla Bugzilla），
   本機證據（profile 內容、snapd 版本）用來確認「修正是否已到達本機」。
---

## 9. 後續追蹤（2026-12-26 重開機回退）：兩個讓「修好又壞掉」的陷阱

Workaround 在 00:15 驗證成功、**重開機後卻回退成只有英文**。追查結果：kernel 在開機時
載入的 policy 不是磁盤上已放寬的檔案。兩個疊加的陷阱：

### 陷阱 A：audit 限流吞掉了 DENIED

開機時 kernel log 只出現一行：

```
kauditd_printk_skb: 154 callbacks suppressed
```

154 條 DENIED 被 rate-limit 吞掉 → 「log 裡沒有 DENIED」是**假陰性**。教訓：grep DENIED
為空時，先確認 audit 沒有 suppressed（`kauditd_printk_skb` 行），再下「沒有被挡」的結論。

### 陷阱 B：snapd 載入 profiles 目錄下的「所有」檔案，備份檔盖掉 patch

`snapd.apparmor.service` 開機日誌明確列出它載入的檔案清單，裡同時有：

```
/var/lib/snapd/apparmor/profiles/snap.firefox.firefox
/var/lib/snapd/apparmor/profiles/snap.firefox.firefox.bak-pre-fcitx-fix   ← 我的備份！
```

備份檔內容是**未放寬**的原始 profile，但 profile 名稱相同（名稱在檔內，不在檔名），
且載入順序在放寬版**之後** → 開機時最後生效的是未放寬版。00:10 手動
`apparmor_parser -r` 之所以成功，是因為那是即時載入、沒有備份檔干擾；重開機後
snapd 全目錄載入 → patch 被盖。

**修法**：備份檔移出 profiles 目錄（`/var/backups/`）。腳本已更新。

### 陷阱 C（附帶）：fcitx5-gtk client 失败後进入死状态

runtime 的 libFcitx5GClient 5.1.6 在 `Version`/`CreateInputContext` 失败后 clean_up，
只在「服務可用性變化」時重試。實測：policy 修好 + 重啟 fcitx5 后，**執行中的 Firefox
仍不重試**（watcher 的 recheck 没有如預期触发）；重啟 Firefox 才重建 input context。
教訓：修完 policy 后要重啟客户端（或確認 client 有重试路徑），不要假设它自愈。

### 最終驗證狀態

| 检查 | 结果 |
|---|---|
| 備份檔移出 profiles 目錄 | 已執行 |
| Firefox 打中文 | ✅ 正常 |
| 跨重開机存活 | ✅ 已確認（2026-12-26 第二次重開機後 Firefox 輸入正常） |

---

## 10. 後續追蹤（2026-12-26 下午）：peer 放寬後仍有 `Properties.GetAll` 的規則缺口

peer 規則放寬、`apparmor_parser -r` 之後，關鍵的 `InputMethod1.Version`（及 `CreateInputContext`）deny 已消失、中文輸入正常；
但 `journalctl` 仍會看到 Firefox 對 portal inputcontext 物件做唯讀屬性列舉時被拒：

```
dbus-daemon: apparmor="DENIED" operation="dbus_method_call" bus="session"
  path="/org/freedesktop/portal/inputcontext/2"
  interface="org.freedesktop.DBus.Properties" member="GetAll"
  pid=3330 label="snap.firefox.firefox" peer_pid=2714 peer_label="unconfined"
```

- 每 boot 約 2–6 次（boot -4/-3/-2/0；boot 0 例：14:04:12）；`peer_label=unconfined`（fcitx5），不是 peer 名字的問題。
- 原因：snapd 的 fcitx block 只允許 `interface=org.fcitx.Fcitx.InputContext1`（路徑 `/{,org/freedesktop/portal/}inputcontext/**`），
  **沒有** `org.freedesktop.DBus.Properties` 的規則；放寬 peer 不會自動補上介面覆蓋。
- 影響：屬唯讀屬性列舉；建構 input context 與 `InputContext1` 方法已被允許，打字功能應正常（未做互動式驗證）。
- 修法：在 `Allow access to the Fcitx portal` 區塊加一條窄規則（只允許 `{Get,GetAll}`、peer 限 unconfined）：

```
dbus (send)
      bus=session
      path=/{,org/freedesktop/portal/}inputcontext/**
      interface=org.freedesktop.DBus.Properties
      member={Get,GetAll}
      peer=(label=unconfined),
```

  已加入 `cases/2026-12-26-fcitx5-rime-onion-deploy-ubuntu-2404/fix-snap-firefox-fcitx.sh`
  （marker `# p53vm01: allow fcitx portal org.freedesktop.DBus.Properties.GetAll`，可重複執行），
  本機 2026-12-26 14:28 以 root 套用並 `apparmor_parser -r`；需完全重開 Firefox 才會建立新的 input context。
- 驗證：重開 Firefox 後 `journalctl -k -b | grep 'portal/inputcontext'` 應不再出現；若還有，先確認 audit 沒有 suppressed（§9 陷阱 A）。
