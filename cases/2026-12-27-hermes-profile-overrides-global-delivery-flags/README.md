# Case: global "quiet" flags were false, but every profile's block reset them to true

**Tool:** hermes-agent v1.1.1 (multi-profile gateway, 8 named profiles) · **OS:** Ubuntu · **Date:** 2026-12-27

## Symptom

The owner wanted only meaningful finals in the chat. The global config said quiet, yet:

- one 8-hour window delivered **10 messages** where only the final result should have appeared;
- the owner chat had **183 stale kanban notify subscriptions**;
- tool-call progress/interim narration and a compaction duplicate still showed up.

The global keys looked correct:

```yaml
kanban:
  auto_subscribe_on_create: false
display:
  streaming: false
  interim_assistant_messages: false
  tool_progress: off
  long_running_notifications: false
  show_reasoning: false
```

## What was measured

| Question | Answer |
|---|---|
| Effective global `kanban.auto_subscribe_on_create` | `false` |
| Effective value in the 8 named profiles | **`true`** (each profile had a `kanban` block) |
| Old `kanban_notify_subs` rows | **183** |
| Effective `display.interim_assistant_messages` in the 8 profiles | **`true`** |
| Source of the 10 messages in 8h | **8** tool-call interim narrations + **2** Epoch finals (one a compaction duplicate) |
| After rollout | all 8 profiles set: streaming/interim/tool_progress/long_running/show_reasoning off; auto-subscribe false; old subscriptions deleted; only active M subscriptions remain (wake-only) |

## Root cause

A named profile **does not merge the global config** for keys it defines; its own block is the
effective value. The global `false` was therefore a *default*, not the runtime value. The
profile-level `kanban:` and `display:` blocks were generated earlier with `true` and stayed
authoritative across upgrades.

This is the same class as the `local_stream_stale_timeout` example in the handoff: **named
profile files are complete enough to shadow global defaults**. A config audit that only reads
`~/.hermes/config.yaml` (or only one profile) reports the wrong effective state.

## Fix

1. Read the effective value in **every** profile, not just global:
   `hermes -p <profile> config get <key>` (and inspect the stored profile YAML).
2. Set the delivery/notification keys in all profiles:
   - `kanban.auto_subscribe_on_create: false`
   - `display.streaming: false`
   - `display.interim_assistant_messages: false`
   - `display.tool_progress: "off"` (or false)
   - `display.long_running_notifications: false`
   - `display.show_reasoning: false`
3. Delete existing stale subscriptions (183 rows) after confirming there is no active task that
   needs them; future M cards use `wake` only.
4. Roll the owner-delivery invariant into every worker SOUL and root `AGENTS.md` so a new
   profile does not reintroduce the channels.
5. Extend `hermes-upgrade-verify` (v1.4.4) to check all-profile auto-subscribe + display flags,
   so the next upgrade cannot silently reset them.
6. Restart gateway only after the profile files are consistent; verify with an actual chat
   window and subscription counts, not just a config dump.

## Reproduce

```bash
hermes config get kanban.auto_subscribe_on_create
hermes -p secretary config get kanban.auto_subscribe_on_create
# repeat for display.interim_assistant_messages and all 8 profiles
sqlite3 ~/.hermes/kanban.db "select count(*) from kanban_notify_subs;"
```

## Applies to

Multi-profile agent gateways where profile configs shadow global defaults, especially
notification/display switches that have safe-in-global but unsafe-in-profile defaults.
See [playbook 0055](../../playbooks/0055-a-profile-block-overrides-the-global-default.md)
and [playbook 0049](../../playbooks/0049-the-final-message-is-not-the-only-outbound-channel.md).
