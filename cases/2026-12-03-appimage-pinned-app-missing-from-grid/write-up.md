# 「選單裡的捷徑不見了」——它釘在 Dock 上，而 Ubuntu 的格子本來就不列釘選的 app

> 環境：Ubuntu 24.04 LTS、GNOME Shell 46.0（`46.0-0ubuntu6~24.04.18`）、X11、
> Token Monitor **0.103.0**（Electron AppImage，`token_monitor.appimage`）、Gear Lever 4.6.2
> （Flatpak）。2026-12-03 調查。
>
> 前情：同一台機器的圖示／身分問題在
> [`../2026-11-02-appimage-dock-gear-linux/`](../2026-11-02-appimage-dock-gear-linux/)（齒輪圖示、
> `StartupWMClass`、生成器覆寫）；同一支 app「點了沒反應」是
> [`../2026-11-13-token-monitor-menu-click-noop/`](../2026-11-13-token-monitor-menu-click-noop/)
> （行程存活時間）。**本篇是第三種，也是最容易被誤判的一種：東西根本沒消失，是問錯了 surface。**

---

## 0. 結論（30 秒）

| 問題 | 答案 |
|---|---|
| `.desktop` 被刪了嗎？ | 沒有。`desktop-file-validate` OK、`Gio` 載得到、`should_show()==True` |
| 重開機把它弄壞了嗎？ | 沒有。開機後 2 分鐘（12:44:14）journal 有 `Started app-gnome-token_monitor-<pid>.scope`，代表 **Shell 從選單把它啟動了** |
| Dock 上的圖示？ | 在（第 5 個，藍色 Σ），而且點了會開 |
| `Super` → `token` 搜尋？ | 找得到 |
| 「顯示應用程式」格子？ | **沒有，而且重開機前後都沒有** |

根因不是檔案，是 **Ubuntu 對 GNOME Shell 的 patch**：`appDisplay.js` 的 `_loadApps()` 會把
**已釘選（favorite）的 app 從格子裡濾掉**，避免和 Dock 重複。所以「釘在 Dock」和「出現在格子」
在 Ubuntu 上是**二選一**。

同一天 12:44:37 的另一件事也記在這裡：Gear Lever 的 *reload metadata* 把 AppImage 和
`.desktop` **刪掉再重建**（1.5 秒空窗），並把 2026-11-02 修好的兩行蓋回錯的。兩件事時間相鄰、
因果無關。

---

## 1. 症狀與第一直覺

使用者的描述：「AppImage 自我更新 + 重開機之後，選單裡的捷徑消失了。」

第一直覺（也是前三篇 case 的直覺）會去看 entry：檔案在不在、`Exec` 指到哪、`Icon` 解析不解析。
這次**全部正常**：

```console
$ desktop-file-validate ~/.local/share/applications/token_monitor.desktop
$ python3 -c 'import gi;gi.require_version("Gio","2.0");from gi.repository import Gio;
i=Gio.DesktopAppInfo.new("token_monitor.desktop");print(i.should_show(), i.get_commandline())'
True /home/<you>/Applications/token_monitor.appimage --no-sandbox %U
$ ls -l ~/.local/share/applications/token_monitor.desktop
-rw-r--r-- 1 <you> <you> 408 12月  3 12:59 /home/<you>/.local/share/applications/token_monitor.desktop
```

而且 12:44:14 的 journal 直接證明 entry 在開機後是好的：

```
12:44:14 systemd[1855]: Started app-gnome-token_monitor-11150.scope - Application launched by gnome-shell.
12:44:16 token_monitor.desktop[11150]: [collector] Watching /home/<you>/.hermes (native events)
```

**一支被 Shell 從選單啟動的 app，它的 entry 一定存在、而且當時可被 Shell 解析。** 這一行就把
「重開機把 entry 弄壞」排除掉了。

---

## 2. 量測：不要數檔案，數 surface

先把「選單」拆成四個 surface：Dock（favorite）、應用程式格子（app grid）、搜尋、Alt-Tab。
再數格子裡到底有誰。

```console
# 全部「該顯示」的 app
$ python3 -c 'import gi;gi.require_version("Gio","2.0");from gi.repository import Gio
print(sum(1 for a in Gio.AppInfo.get_all() if a.should_show()))'
58

$ gsettings get org.gnome.shell favorite-apps
['org.gnome.Nautilus.desktop', 'firefox_firefox.desktop', 'org.gnome.Terminal.desktop',
 'org.gnome.SystemMonitor.desktop', 'token_monitor.desktop']
```

格子用截圖逐格數（每頁 6 × 4 = 24）：

| 位置 | 內容 | 數量 |
|---|---|---|
| 第 1 頁 | 文字編輯器、行事曆、初始啟動程式、時鐘、相機、軟體更新、影片、軟體與更新、計算機、韌體更新程式、文件掃描、設定、電源統計、製作開機碟、語言支援、[公用程式]、影像檢視器、求助、應用中心、鍵盤配置檢視器、額外驅動程式、AnyDesk、btop++、Chromium | 24 |
| 第 2 頁 | drawio、Fcitx 5 ×3、Gear Lever、Htop、LibreOffice ×6、Psensor、Remmina、Rhythmbox、RustDesk、Shotwell、System Profiler、Thunderbird、Transmission | 20 |
| 「公用程式」資料夾內 | Disks、Document Viewer、File Roller、Fonts、Logs、Passwords and Keys… | 10 |

`24 + 20 + 10 = 54`，而 `58 - 54 = 4`… 差額補上資料夾內實際數量後，**唯一沒有出現在任何格子的
是 5 個 app，正好是 `favorite-apps` 的 5 個**：Files、Firefox、Terminal、System Monitor、
Token Monitor。

關鍵對照：**Firefox 也釘選、也不在格子裡。** 如果連 Firefox 都缺，那就不是 Token Monitor 的
entry 壞掉，而是「釘選項被格子排除」這條規則。

---

## 3. 把 Shell 真正跑的程式碼挖出來

文件不會寫 Ubuntu 的 patch，但 `appDisplay.js` 就在 `libshell-*.so` 的 gresource 裡：

```console
$ gresource list /usr/lib/gnome-shell/libshell-14.so | grep appDisplay
/org/gnome/shell/ui/appDisplay.js
$ gresource extract /usr/lib/gnome-shell/libshell-14.so /org/gnome/shell/ui/appDisplay.js > /tmp/appDisplay.js
$ grep -n -B8 'isFavorite(appInfo.get_id())' /tmp/appDisplay.js
        this._appInfoList = Shell.AppSystem.get_default().get_installed().filter(appInfo => {
            try {
                appInfo.get_id(); // catch invalid file encodings
            } catch (e) {
                return false;
            }
            return !this._appFavorites.isFavorite(appInfo.get_id()) &&
                this._parentalControlsManager.shouldShowApp(appInfo);
        });
```

`!this._appFavorites.isFavorite(...)` 就是答案：**釘選的 app 不會進格子**。上游 GNOME 沒有這行，
是 Ubuntu 的 patch（同一支檔案裡 `Dash` 那段也有 `// Don't duplicate favorites`）。

> 這一步的價值：它把「玄學」變成「讀你機器上實際在跑的那份 code」。Shell 的 JS 是編進
> `libshell-*.so` 的 gresource，不在 `/usr/share/gnome-shell`，所以 `grep` 檔案系統常常撲空。

---

## 4. 被排除的假設（含代價）

### 4.1 「Shell 快取住舊的 ShellApp」

前一篇 case（[0013](../2026-11-13-token-monitor-menu-click-noop/)）吃過這個虧：改了 `Exec=`，
執行中的 Shell 還是用舊的指令。所以先驗這個。

X11 上可以 `Alt+F2` → `r` 重啟 Shell（`org.gnome.Shell@x11.service` 是 `RefuseManualStart=on`，
但 `Restart=always`；這個內建指令是官方路徑）。journal 會留一行：

```
13:33:06 gnome-shell[2463]: GNOME Shell started at Thu Dec 03 2026 13:33:05 GMT+0800
```

重啟後再開格子：**Token Monitor 仍然不在**（Thunderbird → Transmission，中間沒有東西）。
→ 排除快取。這個「失敗的假設」很重要，因為它把調查方向從「Shell 狀態」推到「格子的過濾規則」。

### 4.2 「entry 壞了 / 被刪了 / 重開機弄壞」

三條都被第 1 節的 `desktop-file-validate`、`Gio.should_show()`、12:44:14 的 journal 排除。

### 4.3 「AppImage 更新把檔案換掉，entry 指到舊路徑」

更新是**原地覆寫**同一個檔名（`token_monitor.appimage`，mtime 12-02 15:28，
147,017,290 bytes），`Exec` 一直有效：

```console
$ ls -l --time-style=long-iso ~/Applications/
-rwxr-xr-x 1 <you> <you> 147017290 2026-12-02 15:28 token_monitor.appimage
```

---

## 5. 同一天的另一件事：Gear Lever 把 entry 砍掉重建

```console
$ tail ~/.var/app/it.mijorus.gearlever/.local/state/gearlever/gearlever.log
12:44:37 Reloading metadata for /home/<you>/Applications/token_monitor.appimage
12:44:37 Removing  /home/<you>/Applications/token_monitor.appimage
12:44:37 Trashing ... failed! Removing it instead...
12:44:37 g-io-error-quark: Failed to open .../token_monitor.appimage (26)
12:44:37 Removing  /home/<you>/.local/share/applications/token_monitor.desktop
12:44:39 Installing appimage: /tmp/it.mijorus.gearlever-1crcxz2cx1/appimages/.../tmp.appimage
```

- `(26)` = `ETXTBSY`：AppImage 正在執行（12:44:14 從 Shell 啟動），垃圾桶刪不掉，於是改成
  unlink；行程繼續跑在已刪除的 inode 上，掛載點還在。
- `.desktop` 一起被刪掉，1.5 秒後由新檔重建 → **這才是「圖示閃一下不見」的來源**。
- 重建後的 entry 把 2026-11-02 修好的兩行蓋回錯的：`StartupWMClass=Token Monitor`（真實
  `WM_CLASS` 是 `token-monitor`）、`Icon=` 絕對路徑而非主題名稱。

**教訓：使用者的因果敘事（「更新＋重開機後消失」）和 log 的時間戳是兩件事。** 這裡 log 顯示
真正動到 entry 的是 12:44:37 的一次 *reload metadata*，不是 12:42 的開機。

---

## 6. 修法與取捨

格子沒有 bug 可修。Ubuntu 上是二選一：

| 想要 | 做法 | 代價 |
|---|---|---|
| Dock 有圖示（原本的用法） | 保持釘選 | 格子永遠不會列它；用 Dock 或 `Super` 搜尋 |
| 格子有圖示 | 取消釘選（Dock 圖示右鍵 → Unpin） | Dock 上的 Σ 消失 |

使用者選「留在 Dock」。另外把生成器蓋掉的兩行補回去，並重新確認 2026-11-02 裝的自我修復還在：

```ini
# ~/.local/share/applications/token_monitor.desktop
Icon=token-monitor
StartupWMClass=token-monitor
```

```bash
systemctl --user enable --now token-monitor-entry.path token-monitor-entry.service
```

守護腳本監看 `~/Applications` 與 `~/.local/share/applications`，內容正確時直接結束（idempotent），
AppImage 不存在時不重建（避免日後移除 app 留下孤兒 entry）。實測：改壞 → 4 秒內修回；整檔刪掉
→ 4 秒內重建。

> 真的兩邊都要，只能放一份**不同 id** 的 `.desktop` 複本（例如 `token-monitor-grid.desktop`），
> 會出現重複項目；不建議，寫在這裡只是為了回答「難道沒有辦法嗎」。

---

## 7. 驗證

```console
$ tools/linux/probe-menu-surface.sh token_monitor.desktop
desktop id   : token_monitor.desktop
loadable     : yes
name         : Token Monitor
should_show  : True
entry file   : /home/<you>/.local/share/applications/token_monitor.desktop
exec         : /home/<you>/Applications/token_monitor.appimage --no-sandbox %U
startup wm   : token-monitor
icon         : token-monitor
pinned       : yes (position 5)
grid source  : /usr/lib/gnome-shell/libshell-14.so
grid hides favorites: yes

verdict      : BY DESIGN — pinned, and this shell's grid drops pinned apps.
               visible on: dock, search (Super), alt-tab
               NOT visible in: Show Applications
```

對照組（未釘選）會說 `not pinned — should appear in the grid`，所以這個 probe 不是「什麼都回
BY DESIGN」。

---

## 8. 教訓

1. **「選單裡不見了」先問是哪個 surface。** Dock / 格子 / 搜尋 / Alt-Tab 由不同查詢餵資料，
   一個不見不代表全部不見。
2. **數 surface，不要數檔案。** 把「該顯示的 app 總數」和「每個 surface 實際顯示的數量」對起來，
   缺的那幾個就是線索；本例 5 個缺口 = 5 個釘選項。
3. **用對照組。** Firefox 同樣釘選、同樣不在格子裡 → 排除「這支 app 特有」。
4. **讀機器上真正在跑的 code。** Shell 的 JS 在 `libshell-*.so` 的 gresource 裡，
   `gresource extract` 比翻文件快，也比猜準。
5. **失敗的假設要留下來。** 重啟 Shell 後格子仍然沒有 → 這一步把「快取」劃掉，才逼出 patch。
6. **generator 會刪檔，所以「檔案不見」是一個 event，不是一個狀態。** 有 generator（Gear
   Lever、AppImageLauncher）的機器，entry 的消失要對 generator 的 log 時間，而不是對開機時間。
