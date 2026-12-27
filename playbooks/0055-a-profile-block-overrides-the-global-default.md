# Playbook 0055 — A profile block overrides the global default

**Applies to:** multi-profile agent CLIs/gateways whose profiles have their own config files.
**Answers:** "I set the global flag to false, so why is every profile still sending/doing it?"

## Symptom

Global config says quiet, per-profile behavior says otherwise:

- `display.interim_assistant_messages: false` globally, yet every profile streams interim narration;
- `kanban.auto_subscribe_on_create: false` globally, yet 183 subscriptions exist and keep growing;
- an audit that reads only `~/.hermes/config.yaml` reports the intended state, not the effective one.

## Decision

1. **The effective value is the profile's block, not the global default.** A named profile does not
   merge global keys it defines. Treat global as a template only when keys are absent.
2. **Audit every profile for keys that reset safety defaults.** Enumerate profiles and read the
   effective value (`config get`) plus the stored file. Do not conclude from one config file.
3. **Bulk-fix the profile blocks**, then delete stale runtime state (subscriptions, queued events)
   that the old value created. Fixing config does not remove already-created rows.
4. **Add a verification gate** to the upgrade/run check: assert effective values for all profiles,
   not only the intended global. A future profile creation path must inherit the safe value.
5. **Verify with the observable channel**, not the config file: count notify subscriptions, inspect
   the delivered chat window, check delivered finals; config-only proof is insufficient.
6. **Roll the invariant into every profile's prompt/SOUL and root AGENTS.md** so new workers do not
   re-add the channel. Keep the keys documented in one shared place.
7. **Do not assume a global setting is "more authoritative" because it is at the root.** If a
   profile block exists, it wins; document that precedence where operators will look.

## Verification

- For every profile: `config get <key>` matches the intended safe value.
- Runtime artifact gone: notify subscription count is zero (or only intentional wake rows).
- A real 8-hour window / delivered final has no progress, interim narration, startup notice, or
  duplicate final.
- Upgrade verifier fails if any profile carries the unsafe value after an upgrade.
- Creating/refreshing a profile does not reset the safe key.

## Anti-patterns

- ❌ "global is false, so it is off" — profile block shadows it.
- ❌ checking only the main profile or only the file you edited.
- ❌ fixing config but leaving 183 old subscriptions in the DB.
- ❌ asserting from a config dump while the chat still receives progress.
- ❌ treating this as a UI bug; it is a config precedence/runtime-state issue.
- ❌ fixing one key when the profile block contains a family of related defaults.

## Case

[2026-12-27 Hermes profile overrides global delivery flags](../cases/2026-12-27-hermes-profile-overrides-global-delivery-flags/README.md)
— 8 profiles had `auto_subscribe_on_create=true` and `interim_assistant_messages=true`; 183
subscriptions and 10 messages in 8h (8 interim narrations + 2 finals, one duplicate).
