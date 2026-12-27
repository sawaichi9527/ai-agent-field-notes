# Case: pruning 26k messages left a 516 MB DB; only FTS merge + VACUUM shrank it to 322 MB

**Tool:** hermes-agent v1.1.1 (secretary profile session store, SQLite + FTS) · **OS:** Ubuntu · **Date:** 2026-12-27

## Symptom

The secretary profile stored months of cron-session history. The owner asked to archive the old
Lark main session and prune low-value cron sessions, while preserving valuable intelligence and
keeping a 3-day TTL for automatic investigation data.

After the main-session cleanup:

- `state.db` went **712.1 MB → 512.5 MB** (199.6 MB reclaimed by `sessions optimize-storage`).
- Then pruning **1,416 sessions / 26,535 messages** left `state.db` at **516.1 MB** — the file
  barely shrank despite rows being deleted.
- `sessions optimize-storage --yes` reported: *"Search index is already on the compact layout —
  nothing to do."*
- The file finally shrank only after `sessions optimize`:
  **516.1 MB → 322.0 MB (FTS merge + VACUUM, reclaimed 194.1 MB)**.

## What was measured

| Question | Answer |
|---|---|
| Sessions / messages before C | **2,845 / 67,901** |
| Cron sessions / messages before C | **2,654 / 51,868** |
| Exported archive before prune | **2,634 sessions / 443 MB JSONL** |
| Pruned | **1,416 sessions / 26,535 messages** |
| Kept cron | **1,238 sessions / 25,333 messages** |
| After prune | **1,437 sessions / 41,525 messages**, DB **516.1 MB** |
| `sessions optimize-storage` after prune | **no size change** (FTS compact layout already) |
| `sessions optimize` after prune | **516.1 MB → 322.0 MB** (194.1 MB reclaimed, 2 FTS indexes merged) |
| Old Lark main session archived | **1,892 raw messages / 1,338 rendered**, 26 MB JSONL + 3.4 MB MD; DB 712.1 → 512.5 MB |
| Selection | filter sessions 209; old routine info-scan 1,207; protected high-value 885; recent 120; Forge 123; other 111 |
| Open old sessions skipped by prune | 21 old open cron sessions were reported and skipped (do not force-delete without review) |
| Pre-change DB backup | 517 MB `state.db.bak-20261227-pre-C` |

## Root cause

Two separate issues:

1. **Row deletion is not file reclamation.** The store is SQLite with FTS; `DELETE` frees pages
   inside the file. `sessions optimize-storage` did its compact-layout check but did not run the
   final FTS merge + VACUUM. `sessions optimize` did, and that was the step that reclaimed 194 MB.
   A TTL/retention job that only runs `prune`/`DELETE` will keep a large file even when the row
   counts drop.
2. **A TTL alone is not a selection policy.** The old cron history mixed:
   - high-value watchlist/P2/deep-research records that should remain indexed,
   - old routine scans/filters that were pure noise,
   - open sessions that prune deliberately skips,
   - and no explicit per-item dedup memory to prevent re-processing.

   So the cleanup had to be: **backup first → export all prune targets → choose by content/age →
   prune ended sessions → verify → FTS merge + VACUUM → restart and verify**, not "set TTL and
   delete".

## Fix

1. Back up `state.db` (517 MB) before touching anything.
2. Export the cron history (2,634 sessions, 443 MB JSONL) and the old Lark main session (JSONL + rendered MD).
3. Select prune targets conservatively: all filter sessions + old routine info-scan without
   high-value markers; keep old high-value, recent, Forge, other.
4. Prune **ended** sessions through the official CLI; do not force-delete open sessions.
5. Verify counts (`sessions stats`, source/category counts, high-value IDs present, no placeholder
   titles).
6. Run `sessions optimize` (FTS merge + VACUUM), not just `optimize-storage`; verify DB size and
   `sessions stats`.
7. Restart gateway; confirm Feishu connection and that startup notices remain suppressed.
8. Move to a **3-day TTL** for future automatic investigation artifacts, with `.keep`/pinned
   protection; keep the 443 MB manual session archive outside auto-deletion.

## Reproduce

```bash
hermes -p secretary sessions stats
hermes -p secretary sessions optimize-storage --yes   # may be a no-op
hermes -p secretary sessions optimize                 # FTS merge + VACUUM
ls -lh ~/.hermes/profiles/secretary/state.db
```

## Applies to

SQLite + FTS session stores, cron history retention, DB cleanup, and any TTL cleanup whose
observable goal is disk reclamation. See
[playbook 0056](../../playbooks/0056-prune-is-not-vacuum-and-ttl-is-not-selection.md) and
[playbook 0054](../../playbooks/0054-a-ttl-without-delivery-is-not-a-policy.md).
