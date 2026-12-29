# Case: M/M2 wake went to the owner session, not the cron that "owned" the handler — and `[SILENT]` did not silence internal turns

**Tool:** hermes-agent v1.1.1 (secretary cron + multi-profile gateway, Feishu) · **OS:** Ubuntu · **Date:** 2026-12-27（晚間）  
**Related:** [91d TTL / Fast-Track case](../2026-12-27-hermes-intel-ttl-and-fast-track/)

## Symptom

Two related surprises after the 91d FTW / Digest / Disposal rollout:

1. The 91d prompt and design docs said M/M2 would be handled by the 91d cron job. In reality, M/M2
   wake-up turns entered the **main secretary owner-chat session**, not the cron job; the cron job
   ran only on its 3-hour schedule. The 91d job has `deliver=local`, so even if it had handled M2,
   an immediate report could not have been delivered.
2. Main secretary M-wake turns produced an **internal summary plus `[SILENT]`**. The marker was at
   the end, but the gateway delivered 482 / 418 chars to the owner chat anyway. The retired
   post-filter only inspected cron output and could not see these main-session wake turns.

Also: one scan's M card was created without the "handoff to secretary" line; the coordinator's
M body had no intake instruction, so a silent M would not trigger the new intake.

## What was measured

| Question | Answer |
|---|---|
| 91d cron delivery | `deliver=local`; runs recorded `delivery=nothing sent` |
| M/M2 wake target | **Main secretary owner-chat session**, e.g. `20261227_133139_cfcb0169`; 91d had no corresponding cron run |
| 17:29 internal M2 summary | response 492 chars; gateway delivered **482 chars** |
| 17:44 internal summary | response 428 chars; gateway delivered **418 chars** |
| 19:56 M `t_41b1763a` | Wake into new main session `20261227_185534_2eec5240`; intake 2 candidates → Disposal 177→179; final exactly `[SILENT]`; gateway logged `Suppressing intentional silence marker`; owner received nothing |
| Gateway silent-guard tests | `test_gateway_silence_tokens.py`, `test_response_filters.py`, `test_completion_silence_verdict.py`: **36 passed** |
| FTW immediate live (21:34) | 91d P 20:58 → W probe → M 21:14 → main intake/P2 21:16 → report 21:28 → M2 21:33 → fulfill 21:34 → **owner received immediate report 21:34:56** |
| Digest auto P2 (12-28) | `dg-20261228-871d1d26` and `dg-20261228-e28a3d6a` produced reports; 3 active / Disposal 227 / FTW 0 on 12-29 11:35 |

## Root cause

1. **Wake routing decides ownership, not the prompt text.** M cards are subscribed to the owner
   chat with `wake`; the notifier wakes the session bound to that chat. The 91d cron session is not
   that session. Writing "M handler" in the 91d prompt cannot move a wake turn into the cron job.
2. **`deliver=local` cannot deliver an immediate result.** A local-delivery cron run has no owner
   channel; the immediate FTW report must be delivered by the main secretary that actually receives
   the wake.
3. **Silence semantics were split by turn type but not applied to internal notifications.**
   `is_intentional_silence_response()` was exact-only; the looser
   `is_autonomous_silence_response()` (marker at first/last line, short preamble) was only applied to
   cron/webhook. The M wake is an internal notification (`display_kind=internal_notification`,
   `turn_origin=kanban_wake`), so "private note + `[SILENT]`" passed through.
4. **The P→M handoff was not a required field.** One M card omitted the intake instruction; the
   coordinator could legally write a M body that never asked secretary to run intake.

## Fix

- **Ownership (A plan):** M/M2 are handled by **main secretary**; the 91d cron only builds scan P
  cards every 3h. Move intake, P2 creation, FTW immediate delivery and Digest attach/dispose into
  the main secretary's `intel-91d-flow` handler. Update 91d prompt, SOULs, coordinator SOUL and
  skills so no one tells the cron to do M/M2.
- **Handoff contract:** P body must keep `後續（給 secretary）`; M body must carry intake/FTW/Digest
  instructions; coordinator SOUL enforces it.
- **Gateway silent guard:** apply the autonomous silence check to machinery turns (internal
  notification / kanban wake), while human turns keep exact-only semantics. Changes in
  `gateway/response_filters.py`, `run_turn_persistence.py`, `run_turn.py`, `reply_delivery.py`;
  patch stored at `hermes-agent-opc-deploy/patches/silent-guard-internal-wake-20261227.patch`.
- **Verification:** 36 silence tests; live 19:56 exact `[SILENT]`; FTW one-shot live 21:34;
  Digest auto-P2 live 12-28. A later dependency-gating watchdog false positive (M waiting on W
  reported as coordinator queue) was fixed separately — see the 91d case follow-up and playbook
  0054.

## Reproduce

```bash
# Is the wake in the cron job or the owner session?
sqlite3 ~/.hermes/profiles/secretary/state.db \
  "select id,source,datetime(started_at,'unixepoch','+8 hours'),title from sessions order by started_at desc limit 8;"

# 91d job delivery mode
python3 - <<'PY'
import json; j=[x for x in json.load(open('/home/eye/.hermes/profiles/secretary/cron/jobs.json'))['jobs'] if x['id']=='91d908e7d563'][0]
print(j['deliver'])
PY
```

## Applies to

Any multi-agent board/notification system where M or internal wake-ups route to the front chat
session, while cron triggers have a separate delivery mode. See
[playbook 0057](../../playbooks/0057-wake-routing-decides-ownership-and-machinery-silence.md),
[playbook 0049](../../playbooks/0049-the-final-message-is-not-the-only-outbound-channel.md), and
[playbook 0046](../../playbooks/0046-secretary-is-the-upward-gate.md).
