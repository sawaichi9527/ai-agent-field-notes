# Case: a 3-day TTL would expire queued intel before the digest could show it

**Tool:** hermes-agent v1.1.1 (multi-profile, secretary cron) · **OS:** Ubuntu · **Date:** 2026-12-27

## Symptom

主人要求把「自動調查資訊」的自動 outdated 從 30 天改成 7 天，再改成 3 天；但同日量測 secretary 的舊
`fallback-queue` 發現：

- 佇列共 **173** 條；其中 **117** 條 pending、**55** 條 digested（另有 1 條在較晚的巡檢加入）。
- 舊 digest 每日最多一則、每則最多 **5** 條；117 條 pending 要 **23 天**才輪得完。
- 36 條 digested 已超過 7 天；pending 最舊已 **5.9 天**；70 條 pending 在 2–5 天、30 條在 5–7 天。
- 也就是說，若直接把 TTL 綁在 discovery（3 天），大量項目會在「還沒出現在 digest」前就到期；主人觀察到的
  「有價值但忘記兩、三天就自動忽視」其實是 **delivery backlog**，不是 TTL。

同時，舊流程還有兩個結構問題：

1. **watchlist 命中直接 immediate P2**；主人沒有中間的確認閘門，也無法表達「這個目標我特別要即時追」。
2. **非 watchlist 高價值**只有 fallback queue 一條路；沒有 dedup memory，已處理、已忽略、已過期的資訊會再進來。
3. 繁中後置過濾器（`4e1a`）直接由 bot 送飛書，會繞過任何新的 Digest/Disposal 閘門；`pushed_items`、
   `auto_routing_pending`、3 天輸出保留也都綁在這個舊流程上。

## What was measured

| Question | Answer |
|---|---|
| How many fallback items at migration? | **173** |
| Pending vs digested? | **117** pending / **55** digested（migration 前量測） |
| Old digest throughput? | 最多 **5 條/日**、最舊 48h 才進入 digest、一天一則 |
| Oldest pending? | **5.9 天** |
| Digested older than 7 days? | **36** |
| Pending age bands | <2d: 17；2–5d: 70；5–7d: 30 |
| Old 91d cadence | every **90m**（約 16 次/日） |
| Old filter direct-send? | 是：乾淨時由 `lark-cli` 直接發 owner chat |
| New delivery capacity chosen | 每日 **07:00 / 19:00** 兩批，**全部 active**，不設 5 條上限 |
| New Digest TTL | D0 + **72h** → Disposal |
| New Disposal memory | **30 天**（keep=true 除外） |
| New FTW default request TTL | **30 天**，可自訂 |
| Auto-report / session retention | **3 天**（`.keep`／pinned 除外） |
| Live test on 2026-12-27 | 17:40 M 完成；17:43 intake；19:00 Digest Push 實際送出一則（`notification_count=1`） |

## Root cause

這是一個 **state machine 缺位**，不是單一 TTL 數字錯：

- **Admission / delivery / memory 混成同一條 queue**：item 進來就計時，但 queue 的交付能力（5/day）跟不上；
  TTL 到期就刪，會刪掉尚未被看見的項目。
- **舊 `digested` 等於「已通知一次」但沒有到期或確認狀態**；主人回「閱」也沒有把紀錄移出 active。
- **Watchlist / Fallback 只有一條優先級**；「我特別要即時追蹤某個尚未發布的模型」這種 semi-active 意圖，
  只能另外開一個 cron（active）或塞進 passive watchlist，兩者都不合適。
- **沒有共用 dedup memory**；已處理的項目沒有地方記住，於是重複進入 queue。
- **舊 filter 是獨立投遞路徑**；即使新增閘門，filter 仍可直接把 91d 輸出送給主人。

## Fix

1. **只套用到 91d**：FTW / Digest / Disposal 是 91d 專用；其他 cron job 不混用。
2. **三個角色**：
   - Active：91d cron 每 **3h** 掃描，只建 P。
   - Passive：Watchlist 命中 → 只進 Digest；不 immediate push。
   - Semi-active：**Fast-Track Watchlist（FTW）**，主人額外指定目標；命中 → 即時 P2／報告。
3. **三個計時器分開**：
   - Digest：D0 固定、D0+72h → Disposal；07:00/19:00 全部 active 推送，不設 5 條上限。
   - Disposal：30 天 dedup memory（只存 metadata）。
   - FTW：request 預設 30 天；命中處理完 → Disposal；expired/cancelled → Disposal。
4. **Intake 決策表（1a–1d）**：
   - Disposal 命中 → 丟棄（1c）。
   - FTW active 命中 → `ftw_hit`（唯一 immediate）。
   - Digest 已有 → D0 不變；只有 material update 才更新調查。
   - Watchlist 命中 → 新 Digest D0 + 自動 P2；非 watchlist → Disposal（1d）。
5. **主人回覆是狀態轉移**：`閱/已閱`、`已閱 N`、`深研 N`、`保留 N`、`忽略 N`、`已處理 N`；D0+3 無回覆 → Disposal。
6. **退役舊投遞路徑**：`4e1a` filter、`f1d` fallback digest paused；`pushed_items`、`auto_routing_pending`、fallback queue
   退役；舊 173 條非 watchlist 轉 Disposal metadata；舊 >3 天 eval 報告先移到 retired archive 再啟用 3 天清理。
7. **max_tokens 校正**：Hermes v1.1.1 不讀 `agent.max_tokens`；gufo-35b 上游 512K/128K；舊 monitor 的
   32768/65536/262144 常數已校正。

## Reproduce

```bash
python3 /home/eye/workspace-hermes/cron/scripts/intel_store.py status
python3 /home/eye/workspace-hermes/cron/scripts/intel_store.py intake --file <candidates.jsonl> --dry-run
python3 /home/eye/workspace-hermes/cron/scripts/fast_track_watch.py list
hermes -p secretary cron list
```

Live path（2026-12-27）：`91d` 16:58 建 P `t_821f2a7f` → W `t_879f1495` → M `t_ddbe33e8` 17:40 →
intake 17:43 → Digest 1 active → 19:00 Digest Push 送到 owner（`dg-20261227-c78b5f64`）。

## Applies to

Any scheduled delivery queue that has a retention policy. The reusable rules are in
[playbook 0054](../../playbooks/0054-a-ttl-without-delivery-is-not-a-policy.md).

## Follow-up 2026-12-29 — a dependency-gated M is not a coordinator queue

A `kanban-report-watchdog` message reported `coordinator 排隊中（15 分）` for an M card:

```text
08:09:53  M t_0f298f9b created (todo, parent W t_878461dd running)
08:10:03  W t_878461dd started
08:25:15  watchdog prints: ⏳ [t_0f298f9b] coordinator 排隊中（15 分）
08:25:57  W completed
08:26:04  M started (7 s after W)
08:31:48  M done
```

The M card was **not** queued on coordinator; it was dependency-gated waiting for W, which took
15m54s. The default-profile watchdog (`a323c2a3be84`, every 5m) treated any `todo`/`ready` card
older than `DIGEST_AFTER=900s` with no recent event as `排隊中`, without checking whether a parent
was still running. After the 91d flow moved to every 3h, W scans routinely run >15m, so this
misclassification would recur.

**Fix:** in the `todo`/`ready` branch, compute `active_parents` (parents not done/archived); if any
exist, skip the queue digest. Genuine coordinator queue and running-progress digests remain.
A temp-board test confirmed the gated M is skipped and a todo with a done parent still reports.
