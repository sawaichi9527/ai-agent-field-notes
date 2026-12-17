# Playbook 0047 — A new cron job inherits only what its creation path attaches

**Applies to:** cron/scheduler systems with per-job skills, plugins, or rule attachments.
**Answers:** "why does an old job follow the team rules but a newly created job does not?"

## Symptom

Existing scheduled jobs loaded the shared language/quiet/fallback/footer rules. New jobs created with the
same CLI did not. The job record showed `skills: []`. The shared rules lived in two skills that had been
attached manually to the older jobs, not in a profile-wide default.

## Decision table

| Need | Use |
|---|---|
| Rules that apply to every agent job | explicit shared skill attachment at creation |
| No-agent script job | no prompt skills; stdout is the contract |
| Human/agent creating jobs | dedicated builder skill + repeatable `--skill` flags |
| Detect drift | audit job records for missing required skills |
| Guarantee without human memory | default-attach in the creation path (core patch; separate decision) |

## Shape

```text
create_job(...)
  skills defaults to []
  agent job → must attach shared-rules + template skills
  no-agent → no skills
  audit → report agent jobs missing required skills
```

For this deployment:

```bash
hermes -p secretary cron create '<schedule>' '<prompt>' \
  --deliver local \
  --skill cron-shared-rules --skill cron-prompt-templates
```

## Verification

- Inspect the stored job record, not just the command you typed.
- Audit all agent jobs; exclude no-agent jobs from the skill requirement.
- Confirm no-agent jobs remain skillless and empty stdout is silent.
- Treat "apply shared rules" as a creation-path behavior, not a runtime assumption.

## Anti-patterns

- ❌ assuming profile skills auto-load into every cron job
- ❌ copying the full shared rule text into each prompt (drift)
- ❌ adding a second queue/filter implementation inside a new job
- ❌ claiming a reminder skill is a hard guarantee

## Checklist

- [ ] builder skill defines the creation command
- [ ] every agent job has the shared skills
- [ ] no-agent jobs have no skills
- [ ] audit reports zero missing agent jobs
- [ ] core auto-attach is either implemented and tested or explicitly not claimed
