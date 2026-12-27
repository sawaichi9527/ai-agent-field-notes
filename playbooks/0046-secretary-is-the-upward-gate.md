# Playbook 0046 — The secretary is the upward gate; fix every notification path

**Applies to:** multi-agent systems with a front agent, an orchestrator, background
workers, cron jobs, and chat notifications.
**Answers:** "I set the system to quiet, but the chat still shows progress, acks, previews,
or the wrong language."

## Symptom

A multi-agent chain was updated to hide P/W/M/R progress, but the owner still received:

- a P2 "created" preview rather than only the final report;
- a cron/filter ack such as "dispatched";
- a low-value item because one broad watchlist keyword was hit;
- a final report written partly in Simplified Chinese;
- old session behavior after SOUL/skills changed.

The common causes were separate delivery paths, not failure of the chain itself.

## Decision table

| Concern | Rule |
|---|---|
| Execution | P（dispatch）→ W（work）→ M（merge）→ R（recovery） stays unchanged |
| Presentment | secretary is the only upward gate; workers never message the owner |
| Default | quiet: only high-value final results |
| Optional visibility | digest: one post-task summary; trace: one event timeline with TTL |
| Mid-task previews | P2 creation returns `[SILENT]`; only the final M2 may report |
| Cheap/irrelevant hits | no "pick one" fallback; positive topic hit is not enough if the value gate fails |
| Notification paths | cron output, filter scripts, M notification handler, persistent sessions are separate paths |
| Verification | inspect the final response actually delivered, not every assistant/tool row in state |
| Language | final must be Traditional Chinese; check simplified and full English sentences |

## Shape

```text
cron job output ─┐
filter script ───┼─→ owner
M notification ──┤
persistent chat ─┘

Every path must independently enforce:
  silence for internal progress / acks / P2 previews
  value gate for final results
  Traditional-Chinese gate
```

A value gate is not just a score: watchlist hit, major release, breaking change, security
risk, real test result, or version launch, **and** direct relevance to the owner's stack.
A generic consumer launch and a low-score Show HN are not high value.

## Verification

- Read the final assistant message that the gateway would deliver (the last assistant
  message without tool calls), not merely the session transcript.
- Search for internal markers in delivered finals: chain IDs, P/W/M/R, ledger, "this round",
  "excluded", footer, ack, preview.
- After SOUL/skill changes, start a new session with `/new`; a gateway restart does not
  rewrite an already-loaded persistent session.
- Test a language-containing final with `zh_check.py`; OpenCC s2t comparison catches
  simplified characters that a small stoplist misses.

## Anti-patterns

- ❌ putting the filter only in the cron prompt; the M notification handler is a separate path
- ❌ trusting a filter that sends any non-empty cron output (it can send "dispatched" acks)
- ❌ assuming an intermediate assistant message is hidden; delivery is the last final only
- ❌ giving the model a soft "prefer Traditional Chinese" rule with no gate
- ❌ allowing "create P2" to produce a progress message, then treating the later final as a
  duplicate

## Checklist

- [ ] execution chain and assignees unchanged by display mode
- [ ] every delivery path has the same silence/value gate
- [ ] filters skip `[SILENT]`, acks, chain markers, and internal footers
- [ ] P2 creation emits `[SILENT]`
- [ ] finals contain no chain/ledger/round/internal words
- [ ] delivered finals actually verified
- [ ] new session loaded after SOUL/skill changes
- [ ] Traditional-Chinese gate has a real conversion-based check

## Fallback digest

Keep immediate delivery to the interest list. Queue other high-value items and send a bounded digest:

- daily window with at least 3 pending
- size threshold (10) for bursts
- max age (48h) so small queues do not starve
- max 5 per digest, one digest/day, silent when empty

The digest is a summary only; it does not automatically start deep research. Dedicated project jobs are not an immediate-push exception unless explicitly configured.

## Update 2026-12-27 — fallback digest superseded for 91d

The "Fallback digest" section above describes the 2026-12-15 design (5/day, 48h, one digest/day).
It was measured to backlog 117 pending items against 5/day, and was replaced for job `91d908e7d563`
by **Digest / Disposal / Fast-Track Watchlist** with 07:00/19:00 all-active pushes and 3d/30d TTLs.
See [playbook 0054](0054-a-ttl-without-delivery-is-not-a-policy.md). The upward-gate principle and
outbound-channel audit above still hold.
