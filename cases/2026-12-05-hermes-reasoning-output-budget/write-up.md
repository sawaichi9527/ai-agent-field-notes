# hermes-agent × 本地 reasoning 模型：「could not respond」——輸出預算被思考吃光；外加模型層取樣預設蓋過請求參數的第二個坑

> 環境：Ubuntu（kernel 7.0）· hermes-agent v0.23.6 · 本地 `qwen4-35b-a3b`
> （Qwen4-35B-A3B GGUF，重 reasoning）via LM Studio @ `<LAN-IP>:1234`（262,144 ctx）·
> fallback `aeon` @ `<LAN-IP-2>:1234` · 2026-12-05 21:10–21:42 定位；
> **2026-12-06 梯度 probe 重跑過**。
>
> 前情：同日同機的 Feishu 工具集事故在
> [`../2026-12-05-hermes-v0236-feishu-toolsets-empty/`](../2026-12-05-hermes-v0236-feishu-toolsets-empty/)；
> 同端點「無 `max_tokens` + 迴圈」在
> [`../2026-11-18-lmstudio-token-counter-frozen/`](../2026-11-18-lmstudio-token-counter-frozen/)。

---

## 0. 結論（30 秒）

| 問題 | 答案 |
|---|---|
| 模型死了嗎？ | 沒有。HTTP 200、tokens 有產出（3,566 out / 2,948 reasoning） |
| 為什麼沒有 content？ | 重 reasoning 模型先寫 1,000–1,900 字思考；**輸出預算被思考吃光**，content 停在空字串 |
| 為什麼預算這麼小？ | hermes 主對話**預設不送 `max_tokens`** → LM Studio 套用自己的預設（實測 ~512–1024） |
| 為什麼顯示 "provider failure"？ | 6 次重試拿不到可用內容 → 升級 fallback，且被標成 `unknown` |
| 梯度 | 256→**0 字**／1024→107 字／4096→**1,115 字**／8192→正常（2026-12-06 重跑：256→0 字／4096→339 字） |
| 修法 | `agent.max_tokens: 32768`（7 份設定）；壓縮觸發點 196,608 → 172,032 |
| 第二個坑（同晚） | LM Studio **模型載入層** Repeat Penalty=0 → 所有請求 400 `penalty_repeat must be finite and greater than 0`；請求送合法值**救不回來**——模型層預設優先於請求參數。改回 1.0 + 重新載入 |
| 方法論 | 先做**同提示 A/B 對照**（換模型／換參數）排除提示因素，再歸因模型；第一版診斷「abliterated 版不輸出」就是這樣被推翻的 |

---

## 1. 症狀：fallback 通知，看起來像模型死了

```
⚠️ Model fallback: qwen4-35b-a3b-abliterated-ud via custom could not respond
(provider failure); using aeon via custom.
```

用量證據（secretary profile，2026-12-05 21:09）：

| 模型 | API 呼叫 | 輸入 | 輸出 | reasoning | 結果 |
|---|---|---|---|---|---|
| 主模型 | **6** | 42,598 | 3,566 | 2,948 | 無可用內容 |
| aeon（fallback） | 1 | 6,879 | 808 | 583 | 正常回答 |

**不是連線失敗**——6 次重試都產了 tokens，但都產不出可用內容。最後 fallback 接手、
被標 `unknown`，顯示成「provider failure」。

---

## 2. 第一次誤診：「abliterated 版只思考不回覆」——被 A/B 推翻

第一版診斷把原因歸給 abliterated 模型。2026-12-05 20:5x 的對照實驗
（兩模型同一基底 `Qwen/Qwen4-35B-A3B`；abliterated 版只改寫 78/912 個張量，
834 個 byte-identical）：

| 測試 | 標準量化版 | abliterated 版 |
|---|---|---|
| 純文字提示（max_tokens 2048） | content 488 字 / reasoning 658 字 | content **1,143 字** / reasoning 2,364 字 |
| 工具提示（stream + tools） | `tool_calls`=1、content=0 | **完全相同**（同一個 read_file、同路徑） |

→ 兩個模型行為一致。「工具呼叫時 content 為空」是 agent 模式的正常行為。
**abliterated 版並非不能輸出。**

**方法論：看到「模型不回話」，先做同提示的 A/B 對照，再決定要不要歸咎模型。**
先排除提示／參數因素，再歸因。

---

## 3. 真正的根因：輸出預算（2026-12-05 21:10）

對照實驗（同一句提示「檢查本機自行建立的 skill 清單」）：

| `max_tokens` | `finish_reason` | content | reasoning |
|---|---|---|---|
| 256 | `length` | **0 字** | 1,079 |
| 1024 | `stop` | 107 字 | 336 |
| **4096** | `stop` | **1,115 字** | 1,686 |
| 8192 | 正常 | — | — |

**機制**：Qwen4 是重 reasoning 模型，會先寫 1,000–1,900 字的思考；若輸出預算太小，
思考就吃光額度，`content` 停在空字串，**API 仍回 200**。

**而 hermes 主對話預設不送 `max_tokens`**（`agent.max_tokens` 未設），於是 LM Studio
套用自己的預設值（實測約 512–1024）→ 幾乎每次都被 reasoning 吃光。

**2026-12-06 重跑**（同一端點、同一模型、非串流；完整輸出見 `evidence/`）：

```console
max_tokens=256 : finish=length  content=0 chars     reasoning=1,087 chars
max_tokens=4096: finish=stop    content=339 chars   reasoning=1,677 chars
```

失敗特徵一天後精確重現——不是偶發。（4096 那列用了較短的提示；重點是
「0 字 → 有字」的形狀，字數本身隨提示變。）

---

## 4. 第二個坑（同晚 21:36）：模型層取樣預設蓋過請求參數

在 LM Studio 套用 Qwen4 官方取樣參數（temperature 1.0）後，所有請求 400：

```
Failed to initialize samplers: penalty_repeat must be finite and greater than 0
```

對同一端點送了 6 種組合（完全不帶 penalty、`repetition_penalty=0/1.0`、
`repeat_penalty=0`、`presence_penalty=0.0`）→ **全部 400、同一個錯**。

→ **連明確指定合法值也救不回來**：錯誤值不是來自請求，而是 **LM Studio 模型載入時
的取樣預設**——`Repeat Penalty`（llama.cpp 的 `penalty_repeat`）被設成 **0**，而它
必須 > 0。這是取樣器初始化錯誤，**發生在生成之前**，所以不是內容或預算問題。

**修法**：LM Studio → 該模型 → 推論設定 → **Repeat Penalty 改回 `1.0`** → 重新載入
模型。

---

## 5. 修正與驗證

7 份設定加入：

```yaml
agent:
  max_tokens: 32768
```

`agent.max_tokens` 會流進請求建構（`max_tokens=agent.max_tokens`），同時作為壓縮時的
輸出保留量。

**為什麼是 32768 而不是 8192**：社群實測與模型卡都顯示 8192 太緊——unsloth 模型卡的
官方 benchmark 在 high 模式用 `max_tokens=12288`、仍有 5% 撞上限；生產接入實錄說
2048/4096 會讓思考陷入自我校驗迴圈、明言「調高到 **16384**」；hermes 自己的 Docker
範例設定對 thinking 模型用 65536。

代價：壓縮觸發點由 196,608 降到 **172,032**（`(262,144 − 32,768) × 0.75`），仍可接受。

**驗證（2026-12-05 21:42，Repeat Penalty 改回 1 之後）**：

| 測試 | 結果 |
|---|---|
| 最小請求（`max_tokens=8`） | ✅ HTTP 200（不再 400）；content 0 是因為預算被思考吃光 |
| 原本失敗的提示 + `max_tokens=512` | ✅ 200，但 content=0、reasoning 1,965 字、`finish=length` → 預算太小（§3 的機制） |
| 同提示・**不送** `max_tokens` | ✅ content **1,704 字**、`finish=stop` |

→ 取樣器錯誤已排除；hermes 現在送 `max_tokens: 32768`，不會踩到。

---

## 6. 被推翻的假設

| 假設 | 測試 | 結果 |
|---|---|---|
| abliteration 導致不輸出 | 同提示 A/B（§2） | **推翻**——兩模型行為一致 |
| 串流壞掉 | 非串流 + 較大預算 | **推翻**——兩模型都正常輸出（304/374/124 與 90/322/86 字） |
| provider／連線故障 | 直接 probe + fallback 有成功接手 | **推翻**——HTTP 200；fallback 機制正常 |
| 請求的取樣參數造成 400 | 明確送合法值（§4） | **推翻**——模型載入層預設優先 |
| 「模型不寫」vs「客戶端沒收到可用內容」 | 用量統計（§1） | **settled**——3,566 output tokens 有產出、content 空 → 預算問題，非連線問題 |
| `reasoning_effort: "off"` 可關思考 | 實測 | **500** `Conflicting thinking settings`；Qwen4 要送 `chat_template_kwargs: {"enable_thinking": false}`，且只認 `xhigh/high/low/off`（`medium` 也 500） |

---

## 7. 教訓

1. **reasoning 模型 + HTTP 200 + 空 content = 預算問題**，不是模型問題：先量梯度、
   比較 reasoning 字數 vs content 字數、看 `finish_reason`，再懷疑權重。
2. **客戶端不送參數 ≠ 無限**：LM Studio 會套用自己的預設（~512–1024）。
   沒設的旋鈕也是旋鈕。
3. **模型層取樣預設優先於請求參數**：明確送合法值也救不回來；
   `penalty_repeat must be finite and greater than 0` 是生成前的取樣器初始化錯誤。
4. **同提示 A/B 對照再歸因**：同一句提示換模型／換參數對照，先排除提示因素，
   再歸因模型。
5. **用量統計只證明「有產 token」，不證明「產了可用內容」。**
6. fallback 的 "provider failure" 標籤（`unknown`）會遮住 client 端的預算問題——
   看用量分解，別只看通知文字。

---

## Related

- [`../2026-12-05-hermes-v0236-feishu-toolsets-empty/`](../2026-12-05-hermes-v0236-feishu-toolsets-empty/) —
  同日同機的另一個事故（平台工具集靜默變空）
- [`../2026-11-18-lmstudio-token-counter-frozen/`](../2026-11-18-lmstudio-token-counter-frozen/) —
  同端點家族：無 `max_tokens` + 262144 ctx 的請求跑了 ~100 分鐘
- [Playbook 0014](../../playbooks/0014-frozen-counter-is-a-claim-about-the-ui.md) — 先找
  引擎自己的計數器，再診斷停滯
- [Playbook 0019](../../playbooks/0019-a-timeout-measures-queue-position.md) — timeout
  量到的是什麼、不是什麼
- [Playbook 0029](../../playbooks/0029-http-200-empty-content-is-a-budget-question.md) —
  本案例蒸餾出的可重用方法：預算梯度、同提示 A/B、載入層預設優先於請求參數