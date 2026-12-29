# Playbook 0057 — Wake routing decides ownership; machinery silence is not human silence

**Applies to:** multi-profile agent gateways with a board/notifier, a cron trigger, and an owner
chat session.
**Answers:** "The prompt says job X handles M/M2, so why did the owner session handle it — and why
did `[SILENT]` still send an internal summary?"

## Symptom

- A design doc assigns M/M2 handling to a cron job with `deliver=local`; actual wake turns appear in
  the main owner session and no cron run exists for them.
- The immediate report path cannot deliver, because the cron has no owner channel.
- The main session returns "internal note + `[SILENT]`"; the owner still receives the note.
- An M card has no handoff instruction, so the coordinator can produce a silent M that never runs
  intake.

## Decision

1. **Find the actual wake target before assigning ownership.** Read the owner-session and cron
   sessions, the kanban notify subscriptions (delivery mode), and the job `deliver` value. Prompt
   text is not routing; `wake` on a card subscribed to the owner chat wakes that chat's session.
2. **Put the handler on the session that receives the wake.** If M/M2 wake into main secretary,
   main secretary owns intake, P2 creation, FTW immediate delivery and Digest write-back. The cron
   trigger owns only scheduling/scan dispatch. `deliver=local` cannot send an immediate owner report.
3. **Make the handoff an explicit contract, not a hope.** P body carries "後續（給 secretary）";
   M body carries intake/FTW/Digest instructions; coordinator prompt enforces preservation. Check a
   real M card body, not only the P template.
4. **Audit turn-type silence semantics.** Human turns should be exact-only (a human may write
   `[SILENT]` as content). Internal notifications / machinery turns may use the wider autonomous
   marker (marker at first/last line, short preamble) so a private note cannot leak.
5. **Fix silence at the gateway, not with a post-filter.** A filter that only sees cron `.md` output
   cannot protect main-session wake turns. Add a gateway patch, keep it in the deploy patches list,
   and re-apply it on upgrade.
6. **Verify with tests and a live turn**: internal wake with note + `[SILENT]` → response empty,
   transcript retained; human "answer + `[SILENT]`" → answer delivered. Then verify one live wake
   with the gateway log line (`Suppressing intentional silence marker`) and no owner message.
7. **Health-check every job and state file, not just the main one.** Add a watchdog that checks
   the cron trigger, digest push, retention job, and JSON state readability; set
   `failure_deliver` to the owner channel.
8. **Do not confuse dependency-gated work with queue.** A todo card waiting on a running parent
   (M waiting for W) is not queued on the coordinator. Count only claimable/running cards for queue
   digests.

## Verification

- `sessions` shows the M/M2 wake in the owner session; `executions` shows only scheduled cron runs.
- `job.deliver` is `local` for the trigger; immediate delivery is handled by the owner session.
- M card body contains the handoff; P body has the follow-up line.
- 36 silence tests pass; live internal wake is `[SILENT]` with no owner message; human answer with
  `[SILENT]` still delivers.
- FTW one-shot live: P → W → M → intake → P2 → M2 → fulfill → owner report.
- Health watchdog silent on healthy board; failure_deliver set on digest/retention/watchdog.
- Watchdog skips todo with a live parent; a genuine ready/queue card still reports.

## Anti-patterns

- ❌ putting "M/M2 handler" in a `deliver=local` cron prompt and assuming it owns the wake.
- ❌ trusting SOUL/prompt text over the session store and notification subscriptions.
- ❌ fixing silence only in a cron post-filter; the leak is in the owner session's gateway turn.
- ❌ making human turns use the loose marker check and swallowing real answers containing `[SILENT]`.
- ❌ leaving handoff optional in P→M; one omitted line silently drops intake.
- ❌ using a single-job watchdog for a multi-job pipeline; check status, stale runs, overdue
  schedule, and state JSON.
- ❌ labelling a dependency wait ("M waiting for W") as coordinator queue.

## Case

[2026-12-27 internal wake ownership and silent guard](../cases/2026-12-27-hermes-internal-wake-ownership-and-silent-guard/README.md)
— 91d `deliver=local`; M/M2 wake in main session; 482/418-char internal summaries leaked before
the gateway patch; 36 tests; live exact `[SILENT]`; FTW immediate live 21:34.
