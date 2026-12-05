# Playbook 0029 — "HTTP 200 with empty content" is a budget question, not a provider failure

**Applies to:** any agent CLI talking to any model server (first-hand on LM Studio, but the
reasoning is tool-agnostic), especially when serving a *reasoning* model locally.
**Answers:** the model "could not respond" / returned nothing, yet the API said 200 and usage
was billed. Where did the output budget go — thinking, a server-side default, or the model?

## Why this is a different question from 0014, 0015 and 0019

- [0014](0014-frozen-counter-is-a-claim-about-the-ui.md) is about a **frozen progress counter** →
  a claim about the UI; reconcile the engine's own counter.
- [0015](0015-stale-watchdog-is-a-timing-claim.md) is about a **stale watchdog** → a timing claim
  on a wedged backend.
- [0019](0019-a-timeout-measures-queue-position.md) is about a **response timeout** → queue
  position, not model speed.
- This one is about a **succeeded request with empty content**: the server answered 200, billed
  output tokens, and `content` stopped at an empty string. Nothing failed — the budget was spent
  before any content could be produced. The client's "provider failure" label is a claim, not the
  server's answer.

## Step 1 — read the server-side usage, not the client's error label

Client notifications ("could not respond", "provider failure", "unknown") are the client's
interpretation of retries, not the server's verdict. Get the server-side facts first:

| Fact | Where it lives | What it rules in / out |
|---|---|---|
| HTTP status | response | 200 → not a transport failure |
| usage split (in / out / **reasoning**) | response `usage`, or the agent's own usage stats | tokens billed + empty content → budget story |
| `finish_reason` | response | `length` → the budget ran out; `stop` → it did not |

If tokens were billed but content is empty, stop debugging the connection and debug the budget.

## Step 2 — measure the budget gradient before touching anything

Send the **same prompt** at `max_tokens` ∈ {256, 1024, 4096, 8192} and record content chars,
reasoning chars and `finish_reason` for each:

| max_tokens | finish_reason | content | reasoning | reading |
|---|---|---|---|---|
| 256 | `length` | 0 chars | 1,087 | thinking ate the budget |
| 4096 | `stop` | 339 | 1,677 | the budget is sufficient |

The **shape** is the diagnosis: content 0 + reasoning > 0 + `finish=length` = the model thinks
before it answers, and the budget dies in the thinking. Absolute char counts are prompt- and
model-dependent — the shape is what transfers.

## Step 3 — find out who set the budget

"the client sends no `max_tokens`" does **not** mean unlimited: the server applies its own
default (measured ~512–1024 on LM Studio). Check in this order:

1. the wire payload — is `max_tokens` sent at all?
2. the server's default — what does it apply when the client omits it?
3. the model's thinking volume — how many chars does it write *before* the answer?

Fix at the client (an explicit `max_tokens` sized for the model's thinking volume, not for the
answer), not by retrying the same request.

## Step 4 — A/B on the same prompt before blaming the model

Swap **one variable at a time**: same prompt → different model; same model → different
parameters. When artifacts are comparable (GGUF splits), compare the bytes, not the labels.
Only after the prompt and the parameters are excluded do you attribute behaviour to the model.

The first diagnosis here — "the abliterated variant cannot output" — died on exactly this:
834/912 tensors byte-identical, identical tool-call behaviour on the same prompt.

## Step 5 — load-time defaults beat request parameters

A parameter that is valid **on the wire** can still lose to the server's load-time settings.
On LM Studio: a model-load `Repeat Penalty=0` failed *every* request with
`400 penalty_repeat must be finite and greater than 0`, and sending
`repetition_penalty: 1.0` in the request did **not** fix it — the bad value lived at load time.
Read the server's loaded-model settings, not just the payload. Sampler-initialization errors
happen **before generation**, so they cannot be a content or budget problem at all.

## Evidence

- [`cases/2026-12-05-hermes-reasoning-output-budget/`](../cases/2026-12-05-hermes-reasoning-output-budget/) —
  the incident; the usage split (6 calls, 3,566 output / 2,948 reasoning, no usable content),
  the gradient, the same-prompt A/B, and the 400 trap with its fix
- [`cases/2026-12-05-hermes-reasoning-output-budget/evidence/max-tokens-gradient.txt`](../cases/2026-12-05-hermes-reasoning-output-budget/evidence/max-tokens-gradient.txt) —
  the gradient, the usage evidence and the 400 verification, with timestamps; the 2026-12-06
  re-run reproduces the failure signature one day later

## Limits

- The gradient's absolute numbers are model- and prompt-dependent. What transfers is the
  signature (content 0 + reasoning > 0 + `finish=length`) and the method: measure the gradient,
  then find who owns the budget.
- The load-time-over-request-parameters behaviour and the ~512–1024 default are LM Studio's.
  Other servers have their own defaults — measure, do not assume.
- This playbook does not cover a model that fails *loudly* (connection refused, 5xx, timeout):
  those are transport problems. It only applies when the request succeeded and the content is
  empty.