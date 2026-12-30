# Write-up：DSH 預設 PowerShell 調用適配 MSI 7.6.11 — opencode 的 wrapper 配置只適用 DSH 的「互動終端」接缝，不適用「非互動工具」接缝

- **日期**：2026-12-26（Asia/Taipei）
- **環境**：DSH web GUI（本機），profile `web`（`patchReload: live`），Windows 10 zh-TW（Big5, chcp 950）
- **背景**：`opencode-extension-packs` repo 改版（v2.6.7，commit `e206d2d`/`989c89d`）：不再自托管 PowerShell
  安裝包（`pwsh7-v7.4.6`/`v7.4.22`/`v7.6.10` release 已刪），改「半手動」模式——使用者自官方 GitHub 裝
  MSI 7.6.11 LTS，repo 只保留一個 UTF-8 wrapper（release `pwsh7-wrapper-v1`）。使用者已手动安裝
  `C:\Program Files\PowerShell\7\pwsh.exe`（7.6.11）。任務：DSH 預設調用適配 7.6.11、退役可攜 pack、
  wrapper 更新到 repo 最新版本。
- **英文摘要**：[`README.md`](README.md)；前案（可攜 7.6.10 部署）：
  [`../2026-11-21-dsh-portable-pwsh-terminal-win/`](../2026-11-21-dsh-portable-pwsh-terminal-win/write-up.md)

## 核心問題：opencode 的 `"shell"` → wrapper 配置，是否適用 DSH？

opencode 模型：`opencode.jsonc` 的 `"shell"` 指向 wrapper exe → wrapper 強制 `chcp 65001` + UTF-8 console →
解析 `%ProgramFiles%\PowerShell\7\pwsh.exe`（其次 PATH 上的 pwsh，皆無則 exit 9009），argv 引號保真轉發、
exit code 透傳、**不重定向 stdio（继承控制代碼）**。

DSH 有兩個獨立的 PowerShell 調用接缝，源碼實測（`dsh-pwsh-local`、`dsh-api-terminal-controller`）結論不同：

### 接缝 A：`pwsh` 工具（`pwsh-sandbox` → `dsh-pwsh-local` executor）— 不需要 wrapper

- argv 為 `[exe, -NoLogo, -NoProfile, -NonInteractive, -Command, ENCODING_PREAMBLE + cmd]`，stdout/stderr 經
  **pipe** 收集（`dsh-pwsh-local/src/index.ts` argv()/spawnSpec()）。
- **DSH 自帶 UTF-8 錨定**：每個命令前綴 `ENCODING_PREAMBLE`
  （`[Console]::OutputEncoding = UTF8; $OutputEncoding = UTF8;`），管線輸出本來就是 UTF-8（實測 CJK 正常）。
- **且 .NET 對 redirected stdout 預設即 UTF-8**：實測經 wrapper 啟動的子 pwsh 在管線上下文回報
  `utf-8`——repo 測到的「Big5 console → 950」只發生在**真 console**，pipe 上下文不受 console code page 影響。
- wrapper 放在此接缝只剩副作用：每個命令多一個 `chcp` 子行程 + 一層行程跳轉；chcp 的收益（改 console
  code page）對 pipe 無作用。實測 chcp 輸出也不污染管線（DSH server 無主控台時 chcp 静默失敗；有主控台時
  其訊息寫 console 而非 pipe）。
- **結論**：`pwshPath` 直接指 MSI exe。这也與 DSH 自身的解析順序一致（`resolve.ts` 候選第一位就是
  `%ProgramFiles%\PowerShell\7\pwsh.exe`）；显式配置只是去掉環境依賴、意圖明確。

### 接缝 B：互動終端（`terminal-controller` → PTY）— 需要 wrapper（opencode 模型的 DSH  twin）

- sidebar/底部終端經宿主 `dsh-api-terminal-controller` 以 **PTY**（`spawnTerminal`）spawn
  `[shell.path, ...shell.args]`；終端機模擬器（xterm.js）按 UTF-8 解位元組。
- 真 console 上下文：MSI 7.6.11 `-NoProfile` 在 zh-TW Big5 console（chcp 950）回報
  `[Console]::OutputEncoding` = 950/big5（repo 實測）→ pwsh 寫 Big5 位元組、xterm 按 UTF-8 解 → 亂碼。
- wrapper 的 `chcp 65001` + UTF-8 正是對症的修復；且 wrapper 不重定向 stdio、继承控制代碼 → PTY 安全；
  argv 引號保真、exit code 透傳、解析順序 MSI → PATH → 9009。這正是 opencode `"shell"` 配置的同構映射。
- **結論**：`shell.path` 指 wrapper v1，`args: ["-NoLogo"]` 原樣轉發（已配置 shell 的 args 不被
  `shells.ts` 的 `profile()` 覆寫——那只影響「發現的候選」與環境預設）。

## 執行動作

1. **wrapper 更新**：自 Forgejo release `pwsh7-wrapper-v1` 下載 `pwsh-utf8-wrapper.exe`（5,632 B，
   SHA-256 `53B7E50FD5B0CA017006F47AEB6A271211ABAED842734C8627991AF412894B97`，與 GitHub 同名 release
   asset digest 一致），安裝到 `C:\workspace\bin\pwsh-utf8-wrapper.exe`（取代 5,120 B 舊版
   「pwsh-utf8-wrapper-fixed」），workspace 副本同步。
2. **本地 repo clone 更新**：`C:\workspace\dsh-self-maintenance\opencode-extension-packs`
   `cb93cd8 → 989c89d`（fast-forward，v2.6.7；原本领先的 2 個 docs commit 已被上游收编）。
   wrapper 源碼 `packs/pwsh7/pwsh-utf8-wrapper.cs` 最新 commit `e206d2d`；Forgejo API 與本地檔案的
   大小差（2805 vs 2870）純為 LF/CRLF 行尾差。
3. **cordis.patch.yml 兩處覆寫**：`pwsh-sandbox.pwshPath = C:/Program Files/PowerShell/7/pwsh.exe`；
   `terminal-controller.shell = {path: C:/workspace/bin/pwsh-utf8-wrapper.exe, name: "PowerShell 7.6.11
   (MSI, via pwsh-utf8-wrapper v1)", args: ["-NoLogo"]}`。`patchReload: live` 熱載，无需重启
   （合法 config；前案已验证此机制）。
4. **退役**：刪除 `C:\workspace\bin\pwsh7-7.6.10`（可攜 pack）與 `C:\workspace\bin\pwsh7`（7.4.6 混合坏
   目錄，前案即標記废弃、舊安装脚本曾尝试删除未成）。`C:\workspace\bin` 僅留 wrapper。
   109MB 的 `pwsh7-7.6.10-win-x64.zip` 與舊安装脚本（`install-pwsh7610.ps1`、`download-pwsh7.js`）同日经用户指示删除（原保留作离线歷史；如需重取，上游 Microsoft v7.6.10 release 仍可直接下載 `PowerShell-7.6.10-win-x64.zip`——被刪的只是本 repo 的 re-host release）。

## 驗證證據

- **wrapper 独立測試（管線上下文）**：T1 版本/路徑 → `7.6.11` + `C:\Program Files\PowerShell\7` + `utf-8`；
  T2 CJK 输出正常；T3 argv 保真（含空白/引號/反斜線/尾反斜線，direct vs wrapped 字元碼級 ordinal-equal，
  len=37 全等）；T4 exit code 42 透传；T5 chcp 不污染管線 stdout（僅 `MARKER_XYZ`）。
- **配置生效**：`dsh --profile web --dump-config` 顯示兩处覆写（profile 層压過 bundle 層）。
- **熱載後新調用**：`(Get-Process -Id $PID).Path` → `C:\Program Files\PowerShell\7\pwsh.exe`，版本
  `7.6.11`，`where.exe pwsh` → 同路徑，CJK/utf-8 正常。
- **待使用者實測**：新建 sidebar 終端機 → `$PSVersionTable.PSVersion.ToString()` 應為 `7.6.11`
  （經 wrapper；已開的舊終端機不會被替换——前案 same trap）。

## 残留事项

- DSH server 行程環境仍带一個悬空 PATH 条目 `C:\workspace\bin\pwsh7-7.6.10`（自原始启动器继承，父行程
  已退出無從追溯）；目錄已刪，`where.exe` 正確跳過，無害。重启自同一環境的行程也会继承——不追。
- 旧 field note（2026-11-21 case）與 playbook 0020 描述的可攜部署已被本 case 替换，但「終端由宿主服務
  spawn、改 host config 而非外掛」的结论仍然有效。
