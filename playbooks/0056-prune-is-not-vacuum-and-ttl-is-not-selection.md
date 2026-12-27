# Playbook 0056 — Prune is not VACUUM, and a TTL is not a selection policy

**Applies to:** SQLite/FTS session stores, cron history, agent transcript retention.
**Answers:** "We pruned 26k messages; why is the database still 516 MB, and what should we have deleted?"

## Symptom

Retention runs, row counts fall, but disk does not:

- `sessions prune` deletes rows; `state.db` remains close to its old size.
- `optimize-storage` reports "already compact — nothing to do".
- The final size only drops after an explicit FTS merge + VACUUM.
- Worse, a TTL policy alone has no answer for mixed-value history: high-value items, routine
  noise, open sessions, and archives that must be kept.

## Decision

Separate the problem into **selection**, **deletion**, and **reclamation**:

1. **Back up first.** Copy `state.db` before pruning; record size and backup path.
2. **Export before delete.** Archive the sessions/messages to JSONL first; verify the prune-target
   IDs are actually in the archive (0 missing) before deleting.
3. **Select by content, not only age.** In the measured case:
   - prune all filter/process noise,
   - prune old routine scans that lack high-value markers,
   - keep old high-value, recent, Forge, other,
   - skip open sessions (the official prune already skips them; do not force-delete).
4. **Delete through the official retention command** so FTS/triggers stay consistent.
5. **Reclaim separately.** After prune, verify row counts, then run the command that does
   **FTS merge + VACUUM**. Do not assume `optimize-storage` or `DELETE` shrank the file; check
   `ls -lh`.
6. **Restart and verify runtime**: gateway online, channel connected, startup notice suppressed,
   stats updated.
7. **Then enable TTL** for future auto artifacts, with:
   - keep overrides (`pinned`, `.keep`) for explicitly requested reports,
   - archive directories excluded from auto-deletion,
   - a dry-run mode and a log of removed paths,
   - separate clocks for active queue / dedup memory / removed reports.
8. **Do not apply retention to open/active sessions.** They are in flight; a TTL job that force-
   deletes them can cut a running task. Leave them to normal completion or explicit cleanup.

## Verification

- `sessions stats` matches expected totals; source/category counts match selection.
- No prune target left; high-value IDs still present; no placeholder titles.
- `ls -lh state.db` before/after shows the VACUUM reclaim (in the case: 516.1 → 322.0 MB).
- Archive contains every pruned ID; DB backup exists.
- `gateway status` shows connected; startup notice suppressed.
- Auto-retention dry-run lists expected sessions/reports/work files; `.keep` items absent.

## Anti-patterns

- ❌ "row count dropped, disk must have dropped" — check `ls -lh`.
- ❌ relying on `optimize-storage` alone; it may only report the compact layout.
- ❌ `DELETE`/TTL without a backup or archive.
- ❌ pruning all cron history when the retention policy only covers "noise".
- ❌ forcing open sessions into a TTL purge while tasks may still be running.
- ❌ keeping 443 MB of old sessions indexed just because deleting them is risky — archive and
  keep separate manual archives.
- ❌ a TTL with no keep marker, so a report explicitly requested by the owner is deleted at 3 days.

## Case

[2026-12-27 Hermes session store cleanup](../cases/2026-12-27-hermes-session-store-cleanup/README.md)
— 2,845 → 1,437 sessions, 67,901 → 41,525 messages; 516.1 MB → 322.0 MB only after
`sessions optimize`; archive-first strategy and 3-day auto retention.
