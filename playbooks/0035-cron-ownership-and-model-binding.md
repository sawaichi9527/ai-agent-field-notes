# Playbook 0029 — Cron jobs: who owns them and which model do they run?

**Applies to:** any multi-profile hermes-agent install (or similar agent fleet) where each
profile has its own config, credentials, and scheduled jobs.
**Answers:** "I changed the model/backend, why are scheduled jobs still calling the old one?"
and "where should this cron job live?"

## Rule 1 — the job belongs to the agent, not to the topic

Cron is stored per Hermes home:

```
~/.hermes/cron/jobs.json                 # default agent
~/.hermes/profiles/<p>/cron/jobs.json    # each profile
```

A job uses that profile's `config.yaml`, `.env`, skills, model, and delivery channel.
Official guidance: profile clones do **not** copy cron jobs, precisely because a copied job
would run twice. Don't scatter the same job across profiles.

## Rule 2 — model resolution at fire time

```
per-job pin (model/provider/base_url)
  → cron.model / cron.model_provider
  → profile main model (model.default)
  → HERMES_MODEL / trial
```

- Unpinned = follows the profile model. Change the profile model → cron follows next fire.
- `--pin` / `--model` = frozen; chat model changes don't move it.
- `cron.model` = fleet default; chat model changes don't move it.

## Rule 3 — check the right scope

```bash
hermes -p <profile> cron list
hermes -p <profile> cron doctor
```

Without `-p`, you only see the default/global store. `cron doctor` does not scan every
profile.

## Rule 4 — audit all stores for four things

| Check | Why |
|---|---|
| `model` / `provider` / `base_url` non-null | an intentional or forgotten pin |
| `cron.model` set | a fleet default that overrides the profile model |
| prompt text contains an old endpoint/model | resolution is fine but the prompt calls the old backend |
| job lives in an unexpected profile | wrong credentials/delivery/model |

## Rule 5 — routing: cron triggers, it does not do the work

Add a tag at the top of every prompt:

- `[cron-route: coordinator]` (default): create a parent card for the orchestrator and exit.
- `[cron-route: secretary-direct]`: only formatting/tone, cloud-app operations, or
  read-only monitoring.
- `no_agent`: script/watchdog.

Two-stage pattern (scan + watchlist):

1. cron creates P (orchestrator) to scan → result file.
2. P/M completion wakes the front agent; it compares the result against the watchlist.
3. Match → create P2 for deep research (researcher or external expert); no match → report/push.

## Checklist

- [ ] job is in the intended profile store
- [ ] model/provider/base_url are null unless freezing is intentional
- [ ] `cron.model` is unset unless you want a fleet default
- [ ] prompt has a route tag
- [ ] cron session has the toolset it needs (e.g. `platform_toolsets.cron` includes the board toolset)
- [ ] `hermes -p <profile> cron doctor` is clean
