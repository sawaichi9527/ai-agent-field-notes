# Case: the orchestrator held a worker slot for 25 minutes doing nothing

**Tool:** hermes-agent kanban (multi-profile) · **OS:** Ubuntu · **Date:** 2026-12-13

## Symptom

A multi-step task (orchestrator → workers) took far longer than the work itself. The
orchestrator stayed `running`, emitted heartbeats every minute, and "discovered" a finished
child by polling. While it waited, one of the finite worker slots was occupied by a process
that was not doing work.

## What was measured

| Question | Answer |
|---|---|
| How long did the orchestrator run? | ~25 minutes, mostly waiting; heartbeat every 60s |
| Was the child done earlier? | Yes — the deliverable file existed long before the parent completed |
| Did the orchestrator use dependency links? | No; children were independent ready cards |
| Could the orchestrator be woken on child completion? | Not via chat wake: the gateway's `profile_routes` pinned the chat to the secretary profile, so a wake stamped for the orchestrator was undelivered |

## Root cause

The chain used **polling as the primary coordination mechanism**. hermes already supports
dependency gating:

- `kanban_create --parent` / `kanban_link`: a child stays `todo` until all parents are
  `done`/`archived`; the dispatcher then promotes it.
- terminal events (`completed`, `blocked`, `gave_up`, ...) go to the card's subscribers.

The old design did not use either, so the orchestrator had to stay alive to notice progress,
and failures of a child never advanced the waiting merge card.

## Better shape

```
P (secretary) → orchestrator dispatch run
   ├─ W1..Wn (workers)
   └─ M (merge, parents=[P,W…])
orchestrator completes P and exits
W all done → dispatcher promotes M → orchestrator merge run
```

- No polling; the orchestrator only runs for dispatch and merge.
- Subscriptions: P → user channel; W → passive monitoring; M → user channel.
- If a W blocks, the gated M never runs. A small watchdog creates a recovery card assigned
  to the orchestrator (system → manager), instead of relying on chat wake.
- The worker contract: write deliverable → `kanban_complete(artifacts=[...])`; if stuck,
  `kanban_block(reason)` — never exit silently.

## Reproduce

Create a parent (orchestrator), one child (worker), and a merge card with both as parents.
Watch the events: the merge card stays `todo` until the child is `done`/`archived`; no
heartbeat loop is needed.

```bash
hermes kanban show <parent>
hermes kanban show <merge>     # dependency_wait until parents finish
```

## Applies to

Any orchestrator/worker system with a durable task board. The general rule: **use the
board's dependency gating for ordering; use a watchdog only for liveness and stalled
gating, not as the primary scheduler.**
