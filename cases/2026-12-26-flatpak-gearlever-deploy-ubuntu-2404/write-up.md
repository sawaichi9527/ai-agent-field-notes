# Flatpak + Gear Lever 部署（Ubuntu 24.04.5）與 Token Monitor dock 齒輪修正 — 比對基準

> 2026-12-26 於本機實測驗證。環境：Ubuntu 24.04.5 LTS（GNOME 46，**X11**）、
> flatpak 1.14.6-1ubuntu0.1、Gear Lever 4.6.2（**user 層級**）、libfuse2t64 2.9.9、
> Token Monitor 0.114.0 AppImage（144,884,288 bytes）。
>
> 本案例是 **flatpak+Gear Lever 部署的比對基準**：其他 VM 的 agent 可照第 6 節清單
> 逐項比對，差異即為需要處理的項目。齒輪問題的根因與上游修正細節見伴隨案例
> [`2026-11-02-appimage-dock-gear-linux/`](../2026-11-02-appimage-dock-gear-linux/)
> 與 [playbook 0006](../../playbooks/0006-window-identity-not-icon.md)；本案例記錄
> 24.04.5/X11 上的**重新套用**（0.114.0 仍帶上游 bug）與泛化 guard 工具的組合用法。

---

## 1. 參考指南

[Javis/token-monitor 安裝指南](https://github.com/Javis603/token-monitor)（Ubuntu 24.04.5 LTS
Desktop + Flatpak + Gear Lever 啟動器），五步驟：

1. `sudo apt install -y flatpak`；`flatpak remote-add --user --if-not-exists flathub …`；
   `flatpak install --user -y flathub it.mijorus.gearlever`；登出再登入
2. `flatpak install -y flathub it.mijorus.gearlever`（指南原文；見第 3 節 — 已是 user 安裝時為 no-op）；alias
3. `sudo apt install -y libfuse2t64`（FUSE 前置）
4. 下載 AppImage + `latest-linux.yml`，sha512 比對，`chmod +x`
5. `gearlever --integrate <AppImage>`；`gearlever --list-installed`

指南執行前確認三點：sha512 必須 OK；`--integrate` 要在登出登入後跑（Flathub remote 才生效）；
啟動後 widget 的 OpenCode token 數若為 0，是掃描引擎讀不到 OpenCode 1.2+ 的 SQLite 版面，
不是安裝問題。

## 2. 本機逐步驗證結果

| 指南步驟 | 本機狀態（實測） | 結論 |
|---|---|---|
| 1. flatpak + Flathub | flatpak 1.14.6-1ubuntu0.1（apt）；`flatpak remotes` → `flathub user` | ✅ |
| 1/2. Gear Lever | `flatpak list` → `it.mijorus.gearlever 4.6.2 stable user`（**僅 user 層級**）；alias 在 `~/.bashrc`；autostart 有 | ✅ |
| 3. libfuse2t64 | `ii libfuse2t64 2.9.9-8.1build1` | ✅ |
| 4. AppImage | `~/Applications/token_monitor.appimage`（0.114.0，144,884,288 bytes，可執行）；sha512 驗證由使用者手動下載時完成（指南的驗證程序针对 0.61.0） | ✅（使用者手動） |
| 5. 整合 | Gear Lever log：`15:56:24 Installing appimage: ~/Applications/Token-Monitor-0.114.0.AppImage`；`gearlever.conf` 一筆記錄 `app.dc312d97…`，`default_exec_arguments = --no-sandbox %U`；icon 已抽取到 `~/Applications/.icons/`；desktop entry 已生成 | ✅ |

## 3. 最優解確認：user 層級、單一安裝

- 指南自己註解：「單人桌面不需要系統層級，`--user` 完全不需要 root」→ **user 層級即最優解**。
- 指南步驟 2 的 `flatpak install -y flathub it.mijorus.gearlever`（不加 `--user`）在本機是
  **no-op**（user 層級已存在，flatpak 回報 already installed）；`flatpak list --system` 為空。
  其他 VM 若看到 system 層級也有一份 → 那是多餘安裝，可 `flatpak uninstall --system` 清理
  （非必须，但單一 scope 最好維護）。
- `gearlever --list-installed` 在本機顯示**兩行**（`[0.114.0]` 與 `[Not specified]`，同一
  AppImage 路徑）— 這是 **CLI 顯示瑕疵**：`gearlever.conf` 內只有一筆記錄。比對時以
  conf/DB 的記錄數為準，不要被 list 的行數誤導。

## 4. 指南與现实的差異（比對時注意）

| 項目 | 指南 | 本機實際 | 處理 |
|---|---|---|---|
| 整合後路徑 | `~/AppImages/token_monitor.appimage` | `~/Applications/token_monitor.appimage` | Gear Lever 版本行為差異；entry 與 conf 一致即可，無需處理 |
| OpenCode | 「widget 的 OpenCode token 數非零」 | 本機**未安裝 OpenCode** | 顯示 0 是預期（掃描引擎無目標），非安裝問題 |
| sha512 | v0.61.0、154,943,207 bytes | 本機 0.114.0、144,884,288 bytes | 使用者手動下載；大小/版本隨 release 變動，比對時看 `latest-linux.yml` 而非固定數字 |
| FUSE 錯誤應變 | Command Line Arguments 填 `--appimage-extract-and-run` | 未用到（libfuse2t64 已裝） | 僅當啟動報 FUSE 錯誤時才需要 |

## 5. Dock 齒輪問題：0.114.0 仍帶上游 bug，已用泛化 guard 重新套用

### 5.1 根因（與 2026-11-02 case 相同，上游未修）

從 AppImage 抽出 bundled desktop（0.114.0）：

```ini
# squashfs-root/token-monitor.desktop（上游內建）
Name=Token Monitor
Icon=token-monitor
StartupWMClass=Token Monitor     # ← 上游的錯：app_id 其實是 token-monitor
```

Gear Lever 重建 entry 時：檔名由 `Name` 推導（`token_monitor.desktop`，底線）＋
`StartupWMClass` 原樣沿用上游錯值 → GNOME 的兩條解析規則（① desktop id == app_id +
`.desktop`；② `StartupWMClass` == app_id）**全部 miss** → dock 掉回 `application-x-executable`
（Yaru 齒輪）。

### 5.2 基線 probe（修正前）

```console
$ tools/linux/probe-desktop-match.sh token-monitor ~/Applications/token_monitor.appimage
app_id: token-monitor
rule 1 (id == 'token-monitor.desktop'): MISS
rule 2 (StartupWMClass == 'token-monitor'): MISS
entries matching the window: 0
verdict: FAIL        (exit 1)
```

### 5.3 修正（泛化 guard 工具 + 模板 + path unit）

與 2026-11-02 case 的原始腳本不同，這次用 repo 泛化後的組合：

1. **模板** [`token-monitor.desktop.template`](token-monitor.desktop.template)：正確身份
   （檔名 `token-monitor.desktop`、`StartupWMClass=token-monitor`、`Icon` 指向已抽取的
   1024×1024 PNG、`Exec` 保留 Gear Lever 已驗證可啟動的形式
   `env DESKTOPINTEGRATION=1 … --no-sandbox %U`）。
2. **[`guard-desktop-entry.sh`](../../tools/linux/guard-desktop-entry.sh) `--apply`**：從模板
   安裝正確條目（`desktop-file-validate: OK`），含時間戳備份與 `update-desktop-database`。
3. **刪除底線重複條目** `token_monitor.desktop`。
4. **path unit 防回退**：[`token-monitor-dock-fix.sh`](token-monitor-dock-fix.sh) wrapper
   （清除任何 Exec/TryExec 指向 AppImage 的非正規條目 → 再跑 guard `--apply`）＋
   `~/.config/systemd/user/token-monitor-dock-fix.{path,service}`
   （`PathModified=%h/.local/share/applications`，`WantedBy=graphical-session.target`）。
   AppImage 不存在時 wrapper 與 guard 都 exit 0（uninstall 不會留殘骸）。

### 5.4 驗證（修正後）

```console
$ tools/linux/probe-desktop-match.sh token-monitor ~/Applications/token_monitor.appimage
rule 1 (id == 'token-monitor.desktop'): FOUND  token-monitor.desktop
rule 2 (StartupWMClass == 'token-monitor'): token-monitor.desktop
entries matching the window: 1
  - token-monitor.desktop: show=True icon_ok=True wm_class='token-monitor'
verdict: RESOLVED (identity + icon asset)      (exit 0)
```

模擬 Gear Lever 寫回錯誤檔（18:53:26 建立 `token_monitor.desktop`、`StartupWMClass=Token Monitor`）：

```console
$ journalctl --user -u token-monitor-dock-fix.service -n 3
18:53:26 token-monitor-dock-fix.sh[6615]: token-monitor-dock-fix: removed non-canonical entry token_monitor.desktop
18:53:26 token-monitor-dock-fix.sh[6615]: OK: …/token-monitor.desktop already matches the template
```

**同一秒內收斂**（2026-11-02 case 實測為 4 秒內）。收斂保證：wrapper 與 guard 都只在有
差異時寫檔 → 無寫入 → 目錄無變化 → 不再觸發，不會自我迴圈。

### 5.5 視覺確認（使用者）

Probe 重現的是 shell 的查詢機制；最終裁判是啟動 App 看 dock/選單圖標為蓝色 Σ 而非齒輪。
本機 Token Monitor 目前**不在 dock favorites**（favorites：Nautilus、System Monitor、
firefox、Terminal）— 要固定到 dock 請右鍵圖標 →「我的最愛」。

## 6. 其他 VM 的比對清單（agent 可直接執行）

環境需求：`python3 + PyGObject + Gtk 3 typelib`（probe 用）。以下 `<appimage>` 換成實際
AppImage 路徑（`~/Applications/` 或 `~/AppImages/`，以 `gearlever --list-installed` 為準）。

```bash
# 1. flatpak 與 remotes：單一 flathub remote
flatpak --version                          # 預期 1.14.x
flatpak remotes                            # 預期：flathub（user 或 system，擇一）

# 2. Gear Lever：恰好一份安裝（最優解＝user 層級單一）
flatpak list     | grep -i gearlever       # 預期恰好 1 行
flatpak list --system | grep -i gearlever  # user 層級存在時預期為空

# 3. FUSE 前置
dpkg -l libfuse2t64 2>/dev/null | grep ^ii # 預期已安裝

# 4. AppImage 與整合
ls -la ~/Applications/token_monitor.appimage ~/AppImages/token_monitor.appimage 2>/dev/null
# 預期：恰好一個位置存在、具執行權限
flatpak run --command=gearlever it.mijorus.gearlever --list-installed
# 預期：1 個 app 記錄（list 的顯示行數以 conf 為準，見第 3 節）

# 5. 身份檢查（齒輪問題的核心）
ls ~/.local/share/applications/ | grep -i token
# 預期：只有 token-monitor.desktop（連字號）；出現 token_monitor.desktop（底線）＝需要修正
grep StartupWMClass ~/.local/share/applications/token-monitor.desktop
# 預期：token-monitor（小寫連字號）；"Token Monitor"＝上游錯值未修

# 6. Probe（重現 shell 兩規則查詢）
tools/linux/probe-desktop-match.sh token-monitor <appimage>
# 預期：rule 1 FOUND、rule 2 token-monitor、1 entry、icon_ok=True、RESOLVED、exit 0

# 7. Guard 持續性（防 Gear Lever 重建回退）
systemctl --user status token-monitor-dock-fix.path
# 預期：active (waiting) + enabled；未安装則照第 5.3 節建立

# 8. 模擬回退測試
printf '[Desktop Entry]\nType=Application\nName=Token Monitor\nExec=%s --no-sandbox %%U\nStartupWMClass=Token Monitor\n' "<appimage>" \
  > ~/.local/share/applications/token_monitor.desktop
sleep 3
ls ~/.local/share/applications/ | grep -i token
# 預期：底線條目已被清除、正確條目完好

# 9. 視覺確認
# 啟動 App → dock/選單圖標＝蓝色 Σ，非齒輪
```

**比對原則**：檢查的是**不變量**（正確身份條目存在＋自動修正機制生效），不是實作細節。
2026-11-02 case 的原始 guard（`token-monitor-dock-fix.sh` 內建 rename/dedupe）與本案例的
泛化組合（guard 工具＋模板＋薄 wrapper）都收斂到同一狀態；兩者並存時以 probe 通過為準。

## 7. 可迁移的教訓

1. **指南的「最優解」註解比指南的指令可信**：步驟 2 的不加 `--user` install 與步驟 1 的
   `--user` install 並存時，實測狀態（`flatpak list --system` 空）才是事實。
2. **CLI 顯示行數 ≠ 記錄數**：`--list-installed` 的兩行對應 conf 裡的一筆記錄；比對資料
   狀態要讀後端檔案，不要讀呈现层。
3. **上游 bug 不會因為你修過而消失**：0.84.0 → 0.103.0 → 0.114.0 都帶
   `StartupWMClass=Token Monitor`；每次 AppImage 更新後 guard 必須在場（path unit 而非
   一次性修復）。
4. **Probe 先於修正**：基線 `FAIL`（0 entries）與修正後 `RESOLVED`（1 entry、icon_ok）
   是同一個工具、同一組規則的前後對照 — 這才是可比的證據。

---

## 8. p53vm01 复验（2026-12-26，agent 执行全流程）＋ 两条操作差异

第二台 VM（p53vm01，Ubuntu 24.04，GNOME 46 X11）由 agent 从裸状态部署到全绿，§6 清单
逐项通过：flatpak/flathub user remote、Gear Lever 4.6.2 user 单一 scope、libfuse2t64、
sha512 吻合 `latest-linux.yml`、integrate 成功、guard+path unit 套用、probe RESOLVED、
模拟回退同秒收敛、使用者视觉确认 dock 图标为蓝色 Σ。过程中发现两条指南未载的操作差异：

### 8.1 `gearlever --integrate` 是互动式的：非 tty 环境必须管进 `y`

CLI 在整合前印出资讯表并问 `Do you really want to integrate this AppImage? (y/N)`。
agent session（无 tty）直接跑会在 `input()` 上 EOFError traceback 而**不做任何事**，
且 stdout 已印完资讯表，容易误判为成功。正确做法：

```bash
echo y | flatpak run --command=gearlever it.mijorus.gearlever --integrate <AppImage>
```

判读成功与否看后端：`gearlever.conf` 出现 `[app.<hash>]` 记录、icon 目录与 desktop
entry 生成——不要看 CLI 是否印完表。

### 8.2 Gear Lever 版本行为：AppImage 副本落点随版本变（`~/AppImages/` vs `~/Applications/`）

p53vm01 上 Gear Lever 把 AppImage **复制**到 `~/AppImages/token_monitor.appimage` 并让
entry 的 Exec/TryExec 指向该副本（使用者手动下载的正本留在 `~/Applications/`，文件名也
不同）。模板与 wrapper 的 `APPIMAGE` 路径必须按本机实际落点适配，否则 `--require`
判定 AppImage 不存在而静默 skip。适配方式：wrapper 内 `APPIMAGE=` 一行 + 模板内
`${HOME}/…` 路径；其余逻辑（去非正规条目 → guard 重套）与落点无关。

### 8.3 与基准机一致的预期项

- Token Monitor 不在 dock favorites：需使用者右键 →「我的最愛」固定。
- OpenCode token 数 0：未装 OpenCode 1.2+ 时为预期（扫描引擎无目标）。

**Addendum (2026-12-26, p53vm01 user policy):** the AppImage and its extracted `.icons/`
were subsequently moved out of Gear Lever's `~/AppImages/` into `~/Applications/` (the
`~/AppImages/` directory removed entirely); `gearlever.conf` `file_path`, the desktop
template and the wrapper were repointed, the guard re-applied the canonical entry
(`desktop-file-validate: OK`), and the probe reports RESOLVED at the new path. The repo
reference copy's `~/Applications/` baseline now matches both machines, so the §8.2
adaptation note applies only to machines where Gear Lever's managed directory is still
`~/AppImages/`.

**Addendum 2 (2026-12-26, p53vm01): “啟動沒反應” is an Electron GPU fatal, not an
integration fault.** On the VMware VM the AppImage starts, runs ~20 s, then dies with

```
FATAL:content/browser/gpu/gpu_data_manager_impl_private.cc:389]
GPU process isn't usable. Goodbye.
```

after repeated `GPU process launch failed: error_code=1002` (virtual GPU / llvmpipe).
The window never appears, which reads as “Gear Lever does nothing” — but a manual
command-line launch reproduces the identical crash, proving the layer is the AppImage
runtime, not Gear Lever. Fix: add `--disable-gpu` to the launch arguments in **both**
places that carry them — the canonical desktop entry (`Exec=`, via template + guard) and
`gearlever.conf`'s `default_exec_arguments`. Control test: without the flag the process
dies at ~22 s; with it (also with `--disable-gpu-compositing` or
`LIBGL_ALWAYS_SOFTWARE=1`) it stays alive past 12 s and the window appears.
Lesson: when an AppImage “does nothing”, launch it from a terminal first — the fatal is
in stderr, and the GUI launcher swallows it.
