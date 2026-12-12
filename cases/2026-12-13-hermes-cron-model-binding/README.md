# Case: scheduled jobs kept calling the old model after a fleet switch

**Tool:** hermes-agent v1.x (multi-profile) · **OS:** Ubuntu · **Date:** 2026-12-13

## Symptom

After switching the local inference backend and updating the profile's `model.default`,
interactive chats used the new model, but some scheduled (cron) jobs still called the old
backend/model. The jobs looked "out of control": `cron list` did not show a model, and
`cron doctor` reported healthy.

## What was measured

| Question | Answer |
|---|---|
| Where do cron jobs live? | Per Hermes home: `~/.hermes/cron/jobs.json` for the default agent, and `~/.hermes/profiles/<p>/cron/jobs.json` for each profile |
| Does a job carry a model? | Inspect `model`, `provider`, `base_url`, `pinned` — null/absent means unpinned |
| What is the resolution order? | per-job pin → `cron.model` / `cron.model_provider` → profile main model at fire time |
| Does `cron doctor` scan all profiles? | No — it checks the selected profile (`hermes -p <profile> cron doctor`) |
| Did the prompt still mention the old endpoint? | Yes in some jobs: prompt text hard-coded the old LAN URL/model name |

## Root cause (five independent ways to get this symptom)

1. **Pinned job** — `--pin` or `--model` at creation; changing the chat model never moves it.
2. **Fleet default** — `cron.model` set in the profile; every unpinned job follows it.
3. **Wrong store/profile** — the job lives in another profile or the default home, whose main
   model is still old.
4. **Prompt drift** — the job prompt hard-codes an old endpoint/model; resolution is correct,
   but the agent calls the old URL anyway.
5. **Process env** — `HERMES_MODEL` / systemd environment still points at the old model.

## Reproduce

```bash
# every store, every job
python3 - <<'PY'
import json, pathlib
for p in [pathlib.Path("~/.hermes/cron/jobs.json"), *pathlib.Path("~/.hermes/profiles").glob("*/cron/jobs.json")]:
    jobs = json.loads(p.read_text()).get("jobs", [])
    for j in jobs:
        print(p, j["id"], j.get("model"), j.get("provider"), j.get("pinned"), j.get("enabled"))
PY

# profile-scoped health, not global
hermes -p <profile> cron list
hermes -p <profile> cron doctor

# stale endpoint text in prompts
grep -RIn 'old-model-name\|<OLD-LAN-IP>' ~/.hermes/profiles/*/cron/jobs.json
```

## Fix

```bash
hermes -p <profile> cron edit <job_id> --unpin          # follow profile model again
hermes -p <profile> cron edit <job_id> --model <new> --provider <p>  # intentional freeze
# optional: set a fleet default
hermes -p <profile> config set cron.model <new>
```

Then remove stale endpoints/model names from prompts and run `cron doctor` per profile.

## Applies to

Any multi-profile Hermes install. The general rule: **cron jobs are bound to the agent
(profile) and its delivery channel**, not to the chat you are currently using. One profile
per store; one model per store; no duplicate schedules across profiles.
