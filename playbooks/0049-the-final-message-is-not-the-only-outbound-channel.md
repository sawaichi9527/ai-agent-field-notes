# Playbook 0049 — The final message is not the only outbound channel

**Applies to:** agent gateways with tool progress, interim narration, notifier pings, and streaming.
**Answers:** "The agent's final is `[SILENT]`, so why is the owner still seeing internal progress?"

## Symptom

A gate made the assistant's terminal final silent. The owner still saw task cards, attachments, tool lines,
mid-turn narration, long-running status, and gateway startup notices. A final-only audit kept passing.

## Outbound channel map

| Channel | Source | Gate |
|---|---|---|
| assistant final | model final | value gate; `[SILENT]` |
| interim assistant narration | model between tool calls | disable `display.interim_assistant_messages` |
| tool progress | gateway tool events | `display.tool_progress: "off"` |
| long-running status | gateway turn status | `display.long_running_notifications: false` |
| streaming | gateway stream | disable streaming when only finals are wanted |
| kanban notifier pings/attachments | card subscriptions | no P/W subscriptions; M wake-only; auto-subscribe off |
| gateway restart/startup notice | gateway lifecycle | per-platform `gateway_restart_notification: false` |

## Decision

1. Make the final gate necessary but not sufficient.
2. Disable every non-final owner-facing channel for background work.
3. For kanban, separate **wake** (agent internal) from **notify** (owner ping). Background M may wake the gate,
   but must not ping the owner; P/W have no owner subscription.
4. Turn off auto-subscribe for new cards; old subscriptions need cleanup.
5. Verify with an actual chat screenshot, not only persisted finals or gateway send logs.
6. Include a home-channel startup notice in the audit; it is also not a task deliverable.

## Verification

- final is `[SILENT]` and no owner message is sent
- tool progress, interim narration, long-running status, streaming are absent
- no `✅ Kanban ...` pings or attachments appear
- no P/W/M notification rows remain for the owner chat
- no gateway startup notice appears
- gateway log confirms the platform restart notice is suppressed

## Anti-patterns

- ❌ "the final is silent, therefore the turn is silent"
- ❌ treating a kanban notifier ping as the task result
- ❌ verifying only `state.db` assistant finals
- ❌ relying on the assistant to suppress gateway-level progress
- ❌ deleting only visible messages while auto-subscribe keeps recreating subscriptions

## Rollout across profiles

The owner gate is not only a secretary skill. Add a short invariant to every worker SOUL and to the root
`AGENTS.md`:

- board is the worker delivery interface
- owner chat receives only the secretary final
- P/W/M/R card notifications, tool progress, interim narration, streaming, and startup notices are not delivery
- P/W do not subscribe; M uses `wake` only; new-card auto-subscribe is off

Keep profile-specific details (e.g. the exact coordinator subscribe command) in the role that owns them; keep the
shared invariant small enough that it can be copied without creating another rule source.
