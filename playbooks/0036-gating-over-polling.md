# Playbook 0030 — Use the board's gating, not a polling loop

**Applies to:** orchestrator/worker systems with a durable task board (hermes kanban,
similar queue-based agents).
**Answers:** "the orchestrator is running but nothing is happening" and "how do I sequence
stages without holding a process open?"

## Symptom

The orchestrator is `running`, heartbeats every minute, and waits for a child. One finite
worker slot is consumed by the wait. If the orchestrator's process dies, the chain is
silently stuck.

## Decision table

| Need | Use |
|---|---|
| Child must run only after parent finishes | `kanban_create --parent` / `kanban_link` (dependency gating) |
| Orchestrator should run again after all children finish | merge card with `parents=[P, W…]`; dispatcher promotes it |
| Human notification on terminal states | `notify-subscribe` (completed/blocked/gave_up/...) |
| Detect "alive but no progress" | watchdog on heartbeat/event age |
| Child failed; waiting card is gated forever | watchdog creates a recovery card assigned to the orchestrator |

## Shape

```
P (front agent) → orchestrator dispatch run
   ├─ W1..Wn
   └─ M (merge, parents=[P,W…])
orchestrator completes P and exits
W all done → M promoted → orchestrator merge run
```

## Subscription limits

A card can have one notifier per `(task, platform, chat, thread)`. If the gateway's
`profile_routes` pins the chat to the front agent, an orchestrator wake on that chat is
undelivered. In that case:

- keep worker cards on a passive subscription for visibility;
- let the watchdog create a recovery card assigned to the orchestrator;
- the dispatcher wakes the orchestrator through a normal card, not a chat wake.

## Anti-patterns

- ❌ orchestrator stays alive polling children
- ❌ parent completes before the merge is done (premature "done")
- ❌ relying on a chat wake when the profile route belongs to another agent
- ❌ using a watchdog as the primary scheduler instead of gating

## Checklist

- [ ] every stage has a parent link or a gated merge card
- [ ] orchestrator exits after dispatch
- [ ] final card is the only user-facing completion
- [ ] watchdog covers liveness + stalled gating, not ordering
- [ ] worker contract: write deliverable → complete with artifacts; otherwise block
