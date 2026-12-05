# Case: after the v0.23.6 upgrade the Feishu agent "says it will do it" — and does nothing

**Tool:** hermes-agent v0.23.6 (2026.9.24, `a6d60eda2aa6`; multi-profile gateway) + Feishu plugin ·
**Backend:** local `qwen4-35b-a3b` via LM Studio @ `<LAN-IP>:1234` · **OS:** Ubuntu, kernel 7.0 ·
**Date:** 2026-12-05 (identified 22:00) · **Re-verified:** 2026-12-06
**Full write-up:** [`write-up.md`](write-up.md) (Chinese, with the exact commands and DB queries)
**Evidence:** [`evidence/platform-tool-matrix-20261206.txt`](evidence/platform-tool-matrix-20261206.txt)
**Probe:** [`tools/linux/probe-platform-toolsets.py`](../../tools/linux/probe-platform-toolsets.py) —
answers "which platforms resolve to 0 tools right now?" in one read-only run

## Symptom

In Feishu chat the model answers like an agent that has tools — it writes lines such as:

```
本机自建 skill 清單，我直接查。先掃各 profile 的 skills 目錄…
Bash: ls -la /home/<you>/.hermes/skills/ 2>/dev/null; echo "---PROFILES---"; …
```

…and then stops. Nothing executes; LM Studio shows no further prefill/decode, because
`finish_reason=stop` — hermes treats the text as the final answer. The CLI on the same
install works normally, which is the first misleading clue: **different surface, different
toolset configuration.**

## TL;DR

The v0.23.6 `tools/` refactor (322 files, −67,313 lines) introduced `tools/toolsets.py`
and made the per-platform default toolset the composite `hermes-<platform>`. Feishu moved
out of core into a plugin; the plugin registers the `feishu_doc` / `feishu_drive` **tools**
but never the **composite toolset**, so `resolve_toolset('hermes-feishu')` silently returns
`[]`. The model receives **0 tools**, nothing errors, and it can only write tool-shaped
text. The fix is an explicit `platform_toolsets.feishu` list (16 toolsets → 24 tools) in
7 config files.

## The measurement that settles it

| Check | Result |
|---|---|
| `resolve_toolset('hermes-feishu')` | **0 tools** (re-verified 2026-12-06 — still unregistered) |
| `resolve_toolset('hermes-telegram')` | 41 tools (control: composite registered) |
| `resolve_toolset('hermes-homeassistant')` | **0 tools** — same gap; platform unused, left as-is |
| feishu session messages, per-profile `state.db` | **no `role='tool'` rows** in the broken window |
| CLI one-shot (`hermes -z`) | works — tool rows present (cli list → 31 tools) |
| switching the Feishu model | still 0 tool calls → not a model problem |

Session-store evidence (secretary profile, `source='feishu'`, split at the upgrade
2026-12-04 22:41 and the fix 2026-12-05 22:00):

| Window | feishu tool rows |
|---|---|
| before the upgrade | **5,641** |
| broken window (upgrade → fix) | **0** — 6 new sessions; 16 user / 16 assistant messages; **0** assistant messages with structured `tool_calls` |
| after the fix | **62** across 2 sessions — tools flowing again |

Note: the real session store is the **per-profile** `state.db`. The global
`~/.hermes/state.db` `messages` table is legacy (14,815 rows, last write 2026-08-13) —
judging from it tells you nothing about current behaviour.

## Why it looked intermittent for a day

One Feishu session continued from 2026-12-01 still worked at 2026-12-04 22:58 (old tool
snapshot reuse). Every session created after the upgrade had 0 tools — so the breakage
became visible on 2026-12-05, a day after the actual change, and invited misattribution
to "whatever changed today".

## Fix

Explicit list in 7 config files (`~/.hermes/config.yaml` + 6 profiles — `grep -l` confirms
exactly these 7):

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

Backups: `*.bak-20261205-feishu-tools`.

## Verify

16 toolsets → **24 tools**, re-verified 2026-12-06 (includes `skills_list`, `terminal`,
`browser_exec`, `feishu_doc`, `feishu_drive`). Post-fix sessions have tool rows again:
`20261205_221545_faa22436` → 11 tool rows, `20261205_230239_273de14e` → 51 tool rows.
At fix time the maintenance handoff recorded 225 secretary tool rows in the last 24 h
(latest = query time); the 2026-12-06 re-check reads 219 (24 h window drift, same order).

## Lessons

1. **Platform toolsets are per-surface configuration** (`platform_toolsets.<platform>`):
   CLI working proves nothing about the gateway.
2. **A composite toolset that resolves to nothing fails silently** — the model doesn't
   error, it just "talks like it has tools". The absence of an error message is not
   evidence that things are fine.
3. **The reliable check is the session store**: does `messages` contain `role='tool'`
   rows (per-profile `state.db`)? Far better than reading the model's reply.
4. **After a big refactor, audit the platform tool matrix** — the same-day audit also
   flagged `homeassistant` at 0 tools (unused, so left alone).

## Related

- [`../2026-12-05-hermes-reasoning-output-budget/`](../2026-12-05-hermes-reasoning-output-budget/) —
  the other 2026-12-05 incident on the same box (output budget + sampling defaults)
- [`../2026-11-18-coordinator-hung-worker-local-decode-stall/`](../2026-11-18-coordinator-hung-worker-local-decode-stall/) —
  same install, same "looks alive but produces nothing" family, one layer down
- [Playbook 0015](../../playbooks/0015-stale-watchdog-is-a-timing-claim.md) — heartbeat vs
  progress: reconcile the producer's own counters before trusting a liveness signal