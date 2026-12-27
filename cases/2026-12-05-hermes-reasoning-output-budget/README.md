# Case: "could not respond (provider failure)" — the reasoning model's output budget was eaten by thinking

**Tool:** hermes-agent v0.23.6 (multi-profile gateway) ·
**Backend:** local `qwen4-35b-a3b` (Qwen4-35B-A3B GGUF, heavy reasoning) via LM Studio @
`<LAN-IP>:1234` (262,144 ctx); fallback `aeon` @ `<LAN-IP-2>:1234` · **OS:** Ubuntu, kernel 7.0 ·
**Date:** 2026-12-05 (located 21:10–21:42) · **Re-verified:** 2026-12-06 (gradient re-run)
**Full write-up:** [`write-up.md`](write-up.md) (Chinese, with the exact commands)
**Evidence:** [`evidence/max-tokens-gradient.txt`](evidence/max-tokens-gradient.txt) —
gradient measured 2026-12-05, **re-run 2026-12-06**

## Symptom

```
⚠️ Model fallback: qwen4-35b-a3b-abliterated-ud via custom could not respond
(provider failure); using aeon via custom.
```

The primary model appears dead; retries don't help; the endpoint itself is healthy.

## TL;DR

The model was not dead. It is a **heavy-reasoning model**: it writes 1,000–1,900 characters
of thinking *before* the answer. hermes sends **no `max_tokens`** by default, so LM Studio
applies its own default (~512–1024 measured) — the thinking eats the entire budget,
`content` stays empty, and the API still returns **HTTP 200**. Six retries, six empty
contents, then the fallback fires and is labelled `unknown` → displayed as "provider
failure". Fix: `agent.max_tokens: 32768` in 7 configs.

A second, unrelated provider-side trap hit the same night: LM Studio's **model-load**
`Repeat Penalty=0` fails *every* request with
`400 penalty_repeat must be finite and greater than 0` — and explicitly sending a valid
value in the request does **not** fix it, because the load-time default takes precedence
over request parameters.

## The measurement that settles it

Gradient, same prompt (2026-12-05; the 256/4096 rows re-run 2026-12-06 in brackets):

| max_tokens | finish_reason | content | reasoning |
|---|---|---|---|
| 256 | `length` | **0 chars** [0 chars] | 1,079 [1,087] |
| 1024 | `stop` | 107 chars | 336 |
| 4096 | `stop` | **1,115 chars** [339 chars*] | 1,686 [1,677] |
| 8192 | normal | — | — |

\* the re-run used a shorter prompt; the 0 → some-content shape is the signal, the exact
char count is prompt-dependent.

Usage evidence of the failing turn: 6 API calls, 42,598 in / 3,566 out (2,948 reasoning)
/ **0 usable content**. Tokens were generated — the connection was fine.

## Falsified hypotheses

| Hypothesis | Test | Result |
|---|---|---|
| the abliterated variant can't output | same-prompt A/B vs the standard quant | **refuted** — identical tool-call behaviour; 834/912 tensors byte-identical |
| streaming is broken | non-stream + large budget | **refuted** — both models output normally |
| the provider is down | direct probe while the session fails | **refuted** — HTTP 200; the fallback itself worked |
| the request's sampling params caused the 400 | send `repetition_penalty: 1.0` / omit penalty | **refuted** — still 400 → the model-load default |
| "the model doesn't write" vs "the client gets nothing" | usage stats | **settled** — 3,566 output tokens, content empty → budget, not connection |
| `reasoning_effort: "off"` turns thinking off | tried | **HTTP 500** `Conflicting thinking settings`; Qwen4 needs `chat_template_kwargs: {"enable_thinking": false}` and accepts only `xhigh/high/low/off` |

## Fix

```yaml
agent:
  max_tokens: 32768
```

Why 32768 and not 8192: the model card benchmarks at 12288 with 5% still hitting the cap;
community production reports say 2048/4096 sends thinking into a self-check loop and
recommend 16384; hermes' own Docker example uses 65536 for thinking models.
Cost: the compression trigger point moves 196,608 → 172,032 tokens
(`(262,144 − 32,768) × 0.75`) — accepted.

Plus: LM Studio → that model → inference settings → **Repeat Penalty → 1.0** → reload.

## Verify

2026-12-05 21:42 (after Repeat Penalty → 1.0): minimal request → 200; the originally
failing prompt with `max_tokens=512` → 200 but content=0 / reasoning 1,965 /
`finish=length` (budget still too small — the same mechanism); the same prompt **without**
`max_tokens` → content 1,704 chars, `finish=stop`. 2026-12-06 re-run: the 256-budget
signature reproduces exactly (see evidence).

## Lessons

1. **Reasoning model + HTTP 200 + empty content = budget, not model.** Measure the
   gradient (256/1024/4096), compare reasoning chars vs content chars, read
   `finish_reason` — before blaming weights.
2. **A client that sends no parameter is not "unlimited".** The server default applies;
   an unset knob is still a knob.
3. **Load-time sampling defaults override request parameters.** `penalty_repeat must be
   finite and greater than 0` is a *pre-generation* sampler-initialisation error — check
   the load-time settings, not the request.
4. **Same-prompt A/B before attributing to the model.** Swap the model, swap the
   parameter, keep the prompt — rule out the prompt factor first, attribute second.
5. **Usage stats prove tokens were produced, not that usable content was.**
6. The fallback's "provider failure" label (`unknown`) can hide a client-side budget
   problem — read the usage split, not the notification text.

## Related

- [`../2026-12-05-hermes-v0236-feishu-toolsets-empty/`](../2026-12-05-hermes-v0236-feishu-toolsets-empty/) —
  same day, same box: the Feishu agent got 0 tools and "talked like it had them"
- [`../2026-11-18-lmstudio-token-counter-frozen/`](../2026-11-18-lmstudio-token-counter-frozen/) —
  same endpoint family: a request with no `max_tokens` and a 262144 context ran ~100 minutes
- [Playbook 0014](../../playbooks/0014-frozen-counter-is-a-claim-about-the-ui.md) — find the
  engine's own counters before diagnosing a stall
- [Playbook 0019](../../playbooks/0019-a-timeout-measures-queue-position.md) — what a
  timeout measures, and what it doesn't

## Addendum 2026-12-27 — Hermes v1.1.1 retired the `agent.max_tokens` fix

The 2026-12-05 fix (`agent.max_tokens: 32768`) no longer applies on **Hermes v1.1.1**:

- `hermes -p secretary config get agent.max_tokens` warns that the key is **not recognized**.
- The provider docs state Hermes no longer reads `model.max_tokens`, `HERMES_MAX_TOKENS`,
  provider output-cap settings, or `model_overrides.*.*.max_output_tokens`; a custom
  OpenAI-compatible endpoint receives **no automatic output cap**, so the server default applies.
- Current gufo-35b (LiteLLM `/model/info`): `max_input_tokens=524288`,
  `max_output_tokens=131072` (128K). The old global/profile values (32768/65536) were legacy
  leftovers; they were removed from global + 8 profiles (backed up).
- The truncation monitor had the same stale constants (`32768/65536/262144`) and suggested
  "raise max_tokens"; it was corrected to 512K/128K and now only watches
  `finish_reason='length'`. Past 7 days: 0 truncations.

**What still generalizes:** the budget lesson (HTTP 200 + empty content = output budget, check
`finish_reason` and usage) remains true for any endpoint whose server default is low. What changed
is the knob: on v1.1.1 with a custom local endpoint, fix the **server/model output default**
(and the model's thinking budget), not `agent.max_tokens`; verify the effective limit from
`/model/info` and the client's actual request, not from a YAML key that the runtime ignores.
