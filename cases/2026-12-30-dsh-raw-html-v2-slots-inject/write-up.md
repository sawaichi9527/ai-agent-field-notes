# dsh-raw-html-v2 安裝與 slots inject 补丁（2026-12-30，zh-TW）

環境：DSH web GUI（本機）、profile `web`、DSH `0.3.0-rc.5`（內含 cordis `4.2.1`）、pnpm 12.4.2、Windows 10 zh-TW。

## 背景

- v1 `dsh-raw-html`（0.6.0）靠「前端 bundle 补丁」注入渲染能力（改 minified 的 `case"html"` 分支）。
  DSH 0.3.0-rc.1～rc.5 的壓縮器變數名漂移 → 錨點失配 → 卡片不渲染，外掛被停用。
- 同作者 v2 `dsh-raw-html-v2`（0.8.0，GitHub-only）改用官方 Slot API（`conversation.chat.node` /
  `assistant-step`，priority −10）接入，渲染引擎原樣复用 v1 的 `assets/vendor/vcp-engine-v1.js`。
- 使用者在 dsh-market 搜不到 v2，懷疑是否有問題。

## 查詢結論（安裝前）

1. **market  absence 可解釋**：dsh-market 的目錄來源是 `https://awesome-dsh-plugin.com/plugins.json`
   （`dshmarket` 套件自己的 `snapshot` script 所指名；`dshmarket.com` 直接轉址到該站）。
   實際下載索引（18,281 筆）搜尋：`plolpl789` 名下只有 v1。v2 的 `package.json` 為 `"private": true`，
   未發布 npm → npm 驅動的索引永遠收不到它。**GitHub 直裝是官方路徑**（v1 當初也是 `github:` 安裝）。
2. **上游已知損壞**：repo issue #12（open，2026-11-29）「DSH 0.2.3 下卡片不渲染：slots 服務未聲明注入，
   渲染器註冊被靜默跳過」；修復為 PR #13（open、**未合併**，僅 `lib/client.js` +10/−1）。master 最後
   push 早於兩者。
3. **master 未帶修復**：0.8.0 的 `lib/client.js` 仍是
   `var slots = ctx && (ctx.get ? ctx.get('slots') : ctx.slots)`，全檔無 `exports.inject`。
4. **本机 runtime 才是判斷依據**：cordis 4.2.1 `src/reflect.ts` 的 context proxy trap 對 inject 範圍外的
   屬性存取會組出 `cannot get property "X" without inject`；但 `ReflectService.get(name)` 在相同條件下
   回傳 **undefined**。外掛的守衛 `if (!slots || …) return` 因此把「缺 inject 聲明」變成**靜默跳過**——
   與 issue #12 的指紋一致。外掛 README 的相容表只實測到 DSH 0.1.x。

## 實際執行的命令

```powershell
# 1) 移除 v1（plugin manager remove_bundle / dsh plugin --profile web remove dsh-raw-html）
#    → exit 0，dependency 與 lockfile 清理完成

# 2) 安裝 v2（plugin manager install_bundle / dsh plugin --profile web add github:plolpl789/dsh-raw-html-v2）
#    → enabled、application: applied、無警告；宿主端熱生效（system prompt 出現 VCP 協議，無需重啟）

# 3) 對已安裝的 client bundle 套用 PR #13 的兩處修改
$inst = "$env:USERPROFILE\.dsh\profiles\web\node_modules\dsh-raw-html-v2\lib\client.js"

# 修改 A：slots 取得加 try/catch 兜底
#   原：var slots = ctx && (ctx.get ? ctx.get('slots') : ctx.slots)
#   改：
#     var slots = null
#     try {
#       slots = (ctx && ctx.get ? ctx.get('slots') : null) || (ctx && ctx.slots) || null
#     } catch (e) {
#       slots = (ctx && ctx.slots) || null
#     }

# 修改 B：宣告 inject（緊鄰 exports.apply 之前）
#     exports.inject = ['slots']
#     exports.apply = apply

# 4) 語法驗證
node --check $inst   # OK

# 5) 瀏覽器整理頁面（client 層隨頁面載入載入）；「</>」開關預設開；可信模式＝右下角盾徽章
```

也可整包套用上游 diff（PR 未合併時仍可用其 patch）：

```powershell
Invoke-WebRequest "https://github.com/plolpl789/dsh-raw-html-v2/pull/13.diff" -OutFile "$env:TEMP\pr13.diff"
# 檢查补丁是否仍在（更新外掛後若消失即需重套）：
Select-String -Path $inst -Pattern "exports\.inject"
```

## 驗證結果

| 檢查 | 方法 | 結果 |
|---|---|---|
| 宿主層 | 运行中 session 的 system prompt 含 VCP 協議 | 本會話即注入，未重啟 |
| 語法 | `node --check lib/client.js` | OK |
| client 載入 | composer 出現 `lib/client.js` 注入的「</> ON」按鈕 | 整理後出現 |
| 渲染 | 截圖：VCP 卡片以深色終端機卡片渲染（非原始碼） | 渲染成功 |
| 目錄 | `plugins.json` 搜 `raw-html` | 僅 v1；v2 缺席（預期，npm-private） |

## 教訓

- 外掛的相容声明是「声明」，**本机已安裝的 runtime 才是 oracle**：讀內含 cordis 的 `reflect.ts`
  判斷你的版本在該 seam 的實際行為；README 相容表與 market 列表都會省略。
- 「優雅降級」可以是「靜默失敗」：`if (!slots) return` 是正確程式碼藏著缺 inject 聲明；
  指紋＝「已安裝＋開關可見＋宿主協議有注入，但什麼都不渲染」。
- market 缺席 ≠ 安裝受阻：找目錄的 source of truth 與 npm 發布狀態；git 路徑是一等公民。
- 已安裝 bundle 的本機补丁**會被更新覆蓋**（pnpm 還原 store 副本）：記錄 PR 編號與錨點，重套即機械化。

## 更新檢查機制（2026-12-30）

此插件不在 npm/dsh-market 登錄 → **沒有自動更新通知**，檢查是 agent 與使用者的責任：

- **本機（Windows 10 zh-TW）**：user-global `~/.dsh/AGENTS.md`（`dsh-agent-instructions` 插件已啟用）
  載入兩條規則——部署任何 DSH 外掛前先查本 repo 的症状索引；以及 v2 的定期更新檢查步骤
  （版本比對、PR #13 合併狀態、本機补丁存在性）。提醒機制為 **agent 常駐義務（非排程任務）**：
  session 開始或外掛維護時比對 `~/.dsh/raw-html-v2-update-check.json` 的 `lastCheck`，
  超過 30 天即執行檢查、更新該檔並提醒使用者。
- **其他機器**：clone 本 repo 後，在本機 `~/.dsh/AGENTS.md` 加等價規則（並確認
  `dsh-agent-instructions` 已啟用，profile 預設可能停用）；檢查指令即 above「實際執行的命令」段。
- 更新外掛（pnpm 還原 store 副本）後**必查** `exports.inject` 是否仍在已安裝 `lib/client.js`；
  消失即重套（PR #13 未合併期間）。上游合併後：移除本機补丁、升級到含修复的版本。

相关：[playbook 0058](../../playbooks/0058-a-silent-skip-is-an-inject-declaration.md)；
前案（v1 移除路徑）：[`../2026-11-12-dsh-plugin-remove-unused-patch/`](../2026-11-12-dsh-plugin-remove-unused-patch/README.md)。