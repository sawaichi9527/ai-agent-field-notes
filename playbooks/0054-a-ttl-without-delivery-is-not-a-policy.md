# Playbook 0054 — A TTL without delivery is not a policy

**Applies to:** scheduled intel/notification queues, agent cron jobs, owner-confirmation inboxes.
**Answers:** "Why did our 3-day TTL delete valuable items before the owner ever saw them?"

## Symptom

The queue has a retention number, a digest schedule, and a seen ledger; each looks correct. Yet:

- pending exceeds delivery capacity (e.g. 117 pending vs 5/day);
- a TTL measured from discovery expires items that never appeared in a digest;
- the owner says "valuable things are auto-ignored after 2–3 days, then removed at 7 days";
- processed/ignored items reappear, because there is no durable dedup memory.

The bug is not the TTL number. It is that **admission, delivery, and memory were one record**.

## Decision

Split the lifecycle into three explicit records, and give each its own clock.

| Record | Meaning | Clock / exit |
|---|---|---|
| **Active queue** (Digest) | Owner has not yet seen/decided; D0 is first discovery | 2–3 days from D0 → memory |
| **Memory** (Disposal) | Already shown/acked/ignored/researched/expired; dedup only | 30 days default; `keep=true` exempt |
| **Request** (FTW / fast-track) | Owner explicitly asked to watch a target now | 30 days default; hit → immediate work → memory |

Rules:

1. **Never TTL a queue item before it has been delivered at least once.** If delivery capacity is below intake,
   either lower intake, raise delivery, or start the TTL at first delivery. Do not call the result "outdated".
2. **D0 is immutable.** Re-seeing the same key or updating its investigation must not reset D0.
3. **Only a material delta re-opens work.** New release/CVE/benchmark/policy/correction; not a score bump or reprint.
4. **Owner replies are transitions**, not free text: ack-all, ack-N, research-N, keep-N, ignore-N, processed-N.
5. **Dedup memory beats a seen ledger.** Disposal keeps the canonical keys + disposition metadata; it does not keep
   full reports. Memory TTL is longer than the active queue TTL.
6. **Separate semi-active from passive.** Passive interests belong in a watchlist and may wait for a digest; a target
   the owner explicitly asked to watch should fast-track immediately. Implement it as a list matched by the existing
   scheduled scan — not a new cron per target.
7. **Keep an explicit keep path.** A keep flag/marker must stop both the queue TTL and the report retention; otherwise
   "keep" only protects the metadata.
8. **Scope the machine to one job.** Do not silently apply a job-specific queue/TTL to every cron job.
9. **Retire the old path completely.** A legacy filter that can send directly is still a live bypass even if a new gate
   exists. Pause it, move writers off the old files, archive old reports before enabling auto-deletion.
10. **Make the retention clock visible in the artifact.** Show D0, expiry, state and how to reply; if the owner cannot
    see the deadline, the TTL is just a silent delete.

## Verification

- Dry-run + temp-state tests for: new item, duplicate (D0 unchanged), material update (D0 unchanged), disposed hit
  (drop), non-watchlist (disposal), keep, owner ack, research, and expiry at the boundary.
- Check that queue throughput ≥ intake; if not, report the backlog as the real problem.
- Verify actual delivery (state `notified_at`, `notification_count`, push event), not just that the job is scheduled.
- For auto-retention: dry-run first, move old reports to an explicit archive, verify `.keep`/pinned exemptions.
- Watch the first live run end-to-end: scan → M → intake → digest push → owner reply.

## Anti-patterns

- ❌ "TTL = 3 days, digest = 5/day, so it is fine" — 117 pending says otherwise.
- ❌ resetting D0 on every re-appearance or investigation update.
- ❌ treating "digested once" as "closed"; closing requires owner action or expiry → memory.
- ❌ a per-target cron for every "watch this model" request.
- ❌ putting full reports/sessions in the 30-day memory; keep metadata, keep reports on a shorter TTL.
- ❌ leaving the old direct-send filter running "just in case".
- ❌ applying the mechanism to every cron job by default.

## Case

[2026-12-27 Hermes 91d intel TTL and Fast-Track Watchlist](../cases/2026-12-27-hermes-intel-ttl-and-fast-track/README.md)
— 173 fallback items, 117 pending, 5/day delivery, 36 digested >7d; new Digest/Disposal/FTW machine and first live
07:00/19:00 push.

## Monitoring addendum (2026-12-29)

A queue TTL is not the only place where "age" gets confused with "work is waiting on you". A
board watchdog that reports any todo card older than 15 minutes as `coordinator 排隊中` will also
flag M cards that are merely **dependency-gated** behind a running W (one scan took 15m54s; the M
started 7 s after W finished). Count only cards that are actually claimable — no live parent, no
failed parent — for queue alerts; report dependency waits separately or not at all. See the
follow-up section in the [case](../cases/2026-12-27-hermes-intel-ttl-and-fast-track/README.md).
