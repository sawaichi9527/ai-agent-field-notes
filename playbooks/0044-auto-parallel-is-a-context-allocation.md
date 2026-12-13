# Playbook 0044 — Auto parallel is a context allocation decision, not a model property

**Applies to:** llama.cpp `llama-server` (and similar multi-slot inference servers) serving both
embeddings and a long-prompt VLM.

**Answers:** "Why did the server choose 4 slots?" and "Should every model use the same parallel value?"

## What auto means

In llama.cpp v1.1.1, `--parallel -1` (auto) is implemented as:

```text
n_parallel = 4
kv_unified = true
```

That is a server default, not an embedding-specific tune. A server can therefore show
`total_slots=4` even when the compose file never mentions `--parallel`.

## Measure the right thing

- **Embedding** requests are short and concurrent; 4 slots can improve throughput.
  Measured on bge-m3: 16 concurrent requests, `--parallel 4` ~97.6 req/s vs `--parallel 1` ~40.6 req/s.
- **Long-prompt VLM** requests share a finite KV pool; four slots can exhaust it.
  A qwen VLM with 16k context saw `Context size has been exceeded` under concurrent long prompts;
  `--parallel 1` removed the contention.

## Rule

Set `--parallel` explicitly for every service:

- embedding / short-request service: benchmark 1 vs 4; if 4 wins, write `--parallel 4`
- long-prompt / VLM service: start at `--parallel 1`, then raise only with a measured memory budget

A health check is not a concurrency test. Send N simultaneous requests and record throughput, p95,
and errors.

## Evidence

- bge-m3 16-concurrency: 4 slots gave ~2.4x the throughput of 1 slot with lower p95.
- qwen VLM: 4 slots produced a context-exhaustion 500 under long concurrent prompts; 1 slot returned 200.

## Limits

- Results are model, context, GPU and batch-size dependent; do not copy the numbers.
- `--parallel` does not increase total KV memory; it partitions/shares it.
