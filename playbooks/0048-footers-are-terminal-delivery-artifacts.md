# Playbook 0048 — Footers are terminal delivery artifacts, not status messages

**Applies to:** agent pipelines that expose an audit chain (e.g. `[任務交付檢查鍊]`) to a human.
**Answers:** "should this message carry the full chain, the current flow, or nothing at all?"

## Symptom

A footer requirement was implemented as "every reply needs the chain", then removed for quiet mode to stop
noise. That made final task replies lose their audit trail, while intermediate progress notifications and a
digest carried internal provenance. The chain and the display mode were being conflated.

## Decision table

| Delivery case | Owner gets | Footer |
|---|---|---|
| #1 owner-originated task final | final result | full profile chain + P/W/M/R card chain |
| #2 cron with no output | `[SILENT]` | none; state only |
| #3 cron valuable final | final result | full profile + base/P2/M2 card chain (R only if used) |
| #4 fallback digest at threshold | queued summary | only the current digest flow; no accumulated historical chains |
| intermediate P/W/M/R, P2 preview, queue state | nothing | none |

## Shape

```text
[任務交付檢查鍊] <profile path>｜<card chain>
```

- #1/#3: actual path only; missing data is `(chain incomplete)`, never invented.
- #4: `[任務交付檢查鍊] secretary (direct: fallback-digest; trigger=…; items=N)`.
- Modes (`quiet`/`digest`/`trace`) change presentation volume, not the footer case.
- Digest content uses a user-facing `summary`; internal `why`/M ids/watchlist provenance never enter it.

## Verification

- Test each of #1–#4 as a separate delivery type.
- Confirm #2 emits only `[SILENT]`.
- Confirm #3 final contains the full chain but intermediate notifications do not.
- Confirm #4 has only current-flow footer and no historical card chain.
- Inspect actual delivered finals, not every persisted assistant/tool row.

## Anti-patterns

- ❌ blanket "every reply gets a footer"
- ❌ blanket "quiet mode never gets a footer"
- ❌ putting historical accumulated chains into a threshold digest
- ❌ treating an intermediate P2 creation message as a delivered final
- ❌ deriving footer behavior from the presentation mode instead of the delivery case

## Checklist

- [ ] footer policy is written as delivery cases
- [ ] final vs intermediate is explicit
- [ ] card chain includes base/P2/M2 and R only if used
- [ ] digest footer excludes history
- [ ] display modes do not alter the case
