# hermes-agent v0.23.6：Feishu「只說不做」——平台工具集靜默變空

> 環境：Ubuntu（kernel 7.0）· hermes-agent v0.23.6（2026.9.24，`a6d60eda2aa6`，9-profile
> multi-profile gateway）· Feishu 外掛（v0.23.6 移出 core）· 本地後端 `qwen4-35b-a3b`
> via LM Studio @ `<LAN-IP>:1234` · 2026-12-05 22:00 定位；**2026-12-06 全部實證重跑過**。
>
> 前情：同一天的其他事故（輸出預算、取樣預設）在
> [`../2026-12-05-hermes-reasoning-output-budget/`](../2026-12-05-hermes-reasoning-output-budget/)；
> 同一套安裝的「後端沉默但心跳正常」在
> [`../2026-11-18-coordinator-hung-worker-local-decode-stall/`](../2026-11-18-coordinator-hung-worker-local-decode-stall/)。

---

## 0. 結論（30 秒）

| 問題 | 答案 |
|---|---|
| Feishu agent 有沒有拿到工具？ | **0 個**。`agent.tools = []`，模型只能寫文字 |
| 有沒有報錯？ | **沒有**。複合工具集解析不到時**靜默**變空集合 |
| 為什麼 CLI 正常？ | `platform_toolsets.cli` 有明確清單（20 項 → 31 tools）；**CLI 正常 ≠ gateway 正常** |
| 什麼時候壞的？ | 2026-12-04 22:41 升級 v0.23.6（`git reflog` checkout `a6d60eda`） |
| 根因 | v0.23.6 tools/ 重構把 feishu 移出 core；外掛註冊了 `feishu_doc`/`feishu_drive` **工具**，但沒註冊 `hermes-feishu` **複合工具集** → `resolve_toolset('hermes-feishu')` = ∅ |
| 修法 | 7 份設定加明確 `platform_toolsets.feishu`（16 toolsets）→ 解析 24 tools |
| 判斷法 | 看 **per-profile `state.db`** 的 `messages` 有沒有 `role='tool'`；別看模型回覆，也別看全域 legacy DB |

---

## 1. 症狀：它說要做，但沒有做

Feishu 對話中，模型的回覆長這樣：

```
本机自建 skill 清單，我直接查。先掃各 profile 的 skills 目錄…
Bash: ls -la /home/<you>/.hermes/skills/ 2>/dev/null; echo "---PROFILES---"; …
```

它把 `Bash: …` 寫得像有終端工具可用——但**沒有任何東西被執行**。LM Studio 端也沒有
後續 prefill/decode：`finish_reason=stop`，hermes 把這段文字當成最終答案了。

同一套安裝的 CLI（`hermes -z`）完全正常——這是第一個誤導線索：**介面不同，工具集
設定也不同**。

---

## 2. 證據鏈（2026-12-06 全部重跑，見 `evidence/`）

### 2.1 session store 裡沒有 `role='tool'`

實際的 session store 是 **per-profile** 的 `~/.hermes/profiles/<name>/state.db`；全域
`~/.hermes/state.db` 的 `messages` 表是 **legacy**（實測：14,815 列、最後寫入
2026-08-13）——看那邊對當前行為什麼都得不到。

以 secretary profile 為例，把 `source='feishu'` 的工具列按升級／修法時間切三段
（升級 = 2026-12-04 22:41，修法 = 2026-12-05 22:00）：

```console
$ python3 -   # sqlite3 read-only；完整 query 見 evidence/
feishu tool rows: pre-upgrade=5641  broken-window=0  post-fix=62
```

| 區間 | feishu tool rows | 說明 |
|---|---|---|
| 升級前（… → 12-04 22:41） | **5,641** | Feishu 本來正常 |
| 故障窗口（12-04 22:41 → 12-05 22:00） | **0** | 6 個新開 feishu session；16 user / 16 assistant 訊息；**0** 條 assistant 訊息帶結構化 `tool_calls` |
| 修法後（12-05 22:00 → ） | **62** | 2 個新 session，工具恢復 |

故障窗口裡模型連結構化 tool_calls 都沒送出——收到 0 個工具時，它只能**寫**出
tool-shaped 的文字。這就是「只說不做」的全部樣貌。

### 2.2 換模型沒用

換成 aeon 模型，Feishu 一樣 0 次工具呼叫 → **不是模型問題**。

### 2.3 複合工具集解析為空集合

```console
resolve_toolset('hermes-feishu')        -> 0 tools    # 2026-12-06 重驗證：還是 0（外掛從未註冊）
resolve_toolset('hermes-telegram')      -> 41 tools   # 對照：複合有註冊
resolve_toolset('hermes-homeassistant') -> 0 tools    # 同一個缺口（使用者未用，未補）
```

---

## 3. 根因：v0.23.6 的 tools/ 重構

```console
$ git -C ~/.hermes/hermes-agent show v0.23.5:tools/toolsets.py   # v0.23.5 不存在
$ git -C ~/.hermes/hermes-agent show HEAD:tools/toolsets.py      # v0.23.6 存在
$ git -C ~/.hermes/hermes-agent diff --shortstat v0.23.5 HEAD -- tools/
 322 files changed, 11426 insertions(+), 67313 deletions(-)
```

機制鏈：

1. v0.23.6 引入 `tools/toolsets.py`，平台預設工具集改成複合名 `hermes-<platform>`
   （`_get_platform_tools()` 在沒有明確設定時 fallback 到
   `[_platform_default_toolset(platform)]`）。
2. `DEFAULT_CONFIG.platform_toolsets` 有 telegram / discord / … 的條目，**唯獨沒有
   `feishu`**；feishu 外掛的 `platform_kwargs()` 也沒傳 `default_toolset` →
   回退到 `hermes-feishu`。
3. `hermes-feishu` 只有在「feishu 仍內建於 core」時才會被合成。v0.23.6 把 feishu
   移出 core（外掛化——config 裡的 `_left_core_*` 鍵就是這件事的痕跡），外掛只註冊了
   `feishu_doc` / `feishu_drive` 兩個**工具**，沒有註冊**複合工具集**。
4. `resolve_toolset('hermes-feishu')` 回空集合，**且不報錯**：`agent.tools = []` →
   模型收到 0 個工具。

CLI 不受影響，因為 `platform_toolsets.cli` 有明確清單（實測 20 項 → 31 tools）。

---

## 4. 為什麼「隔天才壞」

2026-12-04 22:58 還有一次 Feishu session 正常運作（維護記錄記為 70 次工具呼叫；
當前 DB 量測故障窗口的 tool rows 為 0，該 70 較可能是該 session 升級前的累計值）——
重點是那是 **12-01 建立的舊 session 續接**，沿用舊工具快照，不是新工具集還解析得到的
證據。12-05 新開的 Feishu session 全部 0 工具（本篇實測：故障窗口 6 個新 session、
0 tool rows）。升級（12-04 22:41）與症狀顯性化（12-05）差一天，容易誤歸因給
「今天改了什麼」。

---

## 5. 修法

7 份設定檔（全域 `config.yaml` + 6 個 profiles；`grep -l` 實測恰好這 7 份）加入明確
清單：

```yaml
platform_toolsets:
  feishu:
    - skills
    - terminal
    - file
    - web
    - memory
    - todo
    - session_search
    - browser
    - code_execution
    - vision
    - delegation
    - cronjob
    - feishu_doc
    - feishu_drive
    - connections
    - clarify
```

備份：`*.bak-20261205-feishu-tools`。

---

## 6. 驗證

```console
# 直接聯集：16 toolsets -> 24 tools（修法驗證數字；含 skills_list、terminal、
# browser_exec、feishu_doc、feishu_drive、web_search …）

# probe（從 hermes 安裝目錄執行；它走 gateway 自己的解析路徑，會在設定清單之上
# 疊加 plugin/MCP toolsets —— 所以是 29 不是 24。訊號是「非空且含
# skills_list/terminal」，不是確切數字）：
$ tools/linux/probe-platform-toolsets.py
config: ~/.hermes (global)
feishu                 16     29  explicit
cli                    20     31  explicit
homeassistant           1      0  explicit  <-- EMPTY
teams / google_chat / yuanbao        0  explicit  <-- EMPTY   # 外掛未安裝，屬預期
# exit 1：global config 裡 homeassistant/teams/google_chat/yuanbao 有明確清單但解析為 0
# （未使用／未安裝，已知可接受）；feishu 不在 EMPTY 清單 = 修法生效。

# 修法後的 session 又有 tool rows（secretary store）：
#   20261205_221545_faa22436: 11 tool rows (12-05 22:16 → 22:19)
#   20261205_230239_273de14e: 51 tool rows (12-05 23:20 → 12-06 00:33)
```

修法當下（12-05 ~22:44）維護 handoff 記錄 secretary profile 近 24 小時 **225** 筆 tool
rows（最新一筆 = 查詢時刻）；2026-12-06 02:16 重驗證為 **219** 筆（24 小時視窗漂移，
同量級），最新一筆 01:57。

---

## 7. 升級後稽核（每次大版更新後該跑的平台工具矩陣）

| 平台 | 工具數 | 狀態 |
|---|---|---|
| cli | 31 | ✅ |
| feishu | 24 | ✅（本次修正後） |
| telegram / discord / whatsapp / slack / signal / qqbot | 41–43 | ✅（複合有註冊） |
| **homeassistant** | **0** | ⚠️ 同一個缺口；使用者確認未使用，不補 |
| teams / google_chat / yuanbao | 0 | 外掛未安裝／非真實平台 |
| api-server | 24 | ✅ |
| cron | 41 | ✅ |

> 重啟後若某平台忽然「只說不做」，先用
> [`tools/linux/probe-platform-toolsets.py`](../../tools/linux/probe-platform-toolsets.py)
> 比對該平台的工具數。

---

## 8. 教訓

1. **平台工具集是獨立設定**：`platform_toolsets.<platform>` 決定每個介面拿到什麼工具。
   CLI 正常不代表 gateway 正常。
2. **複合工具集解析不到時靜默變空集合**：模型不會報錯，只會「講得像有工具」。
   錯誤訊息的缺席不是沒事的證據。
3. **判斷法**：查 per-profile `state.db` 的 `messages` 有沒有 `role='tool'` 列——比看
   模型回覆可靠得多。全域 `state.db` 是 legacy，別被它誤導。
4. **大版重構後稽核矩陣**：這次 322 檔的 tools/ 改動同時暴露了 homeassistant 的 0——
   提前發現比出事再補便宜。

---

## Related

- [`../2026-12-05-hermes-reasoning-output-budget/`](../2026-12-05-hermes-reasoning-output-budget/) —
  同日同機的另一個事故（輸出預算與取樣預設）
- [`../2026-11-18-coordinator-hung-worker-local-decode-stall/`](../2026-11-18-coordinator-hung-worker-local-decode-stall/) —
  同一套安裝：「看起來活著但沒輸出」
- [Playbook 0015](../../playbooks/0015-stale-watchdog-is-a-timing-claim.md) — heartbeat vs
  progress：先對帳生產者自己的計數器，再信任何存活訊號
- [`tools/linux/probe-platform-toolsets.py`](../../tools/linux/probe-platform-toolsets.py) —
  平台工具矩陣 probe（read-only）