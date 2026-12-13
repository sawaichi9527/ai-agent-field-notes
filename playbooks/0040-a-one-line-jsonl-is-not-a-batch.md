# Playbook 0040 — A one-line JSONL file is not a batch, even when `json.loads` succeeds

**Applies to:** any tool that accepts "JSON or JSONL" candidates/records and branches on
`json.loads(whole_file)`.
**Answers:** a scan with exactly one candidate silently reports `0/0` — no match, no error — while
the same scan with two candidates works.

## Symptom

The input file has one JSON object, one line:

```json
{"title":"...","url":"...","hn_score":20}
```

The parser does:

```python
data = json.loads(open(path).read())
candidates = data.get("candidates", [])
```

`json.loads` succeeds (it is a valid JSON object), but the object is the candidate itself, has no
`candidates` key, and becomes an empty list. Output:

```json
{"matched": [], "unmatched_count": 0}
```

No exception, no warning. A real match is lost.

## Fix

Accept every shape explicitly:

```python
if isinstance(data, dict) and "candidates" in data:
    items = data["candidates"] or []
elif isinstance(data, dict):
    items = [data]          # single JSONL line
elif isinstance(data, list):
    items = data            # raw array
else:
    items = []
items = [x for x in items if isinstance(x, dict)]
```

If whole-file parsing fails, fall back to line-by-line JSONL parsing. Keep the fallback.

## Self-check

Always compare counts, not just the JSON shape:

```text
matched + unmatched_count == non-empty input lines
```

If not equal, the parser swallowed input; do not interpret the result as "no match".

## Evidence

- A watchlist matcher silently returned `0/0` for a one-candidate round; the same candidate with a
  second line matched correctly.
- After accepting a single dict, one-line JSONL, multi-line JSONL, and `{"candidates":[...]}` all
  produced the expected counts.

## Limits

- A dict with a `candidates` key that is itself a single object needs its own normalization; do not
  assume the value is always a list.
- Line-by-line fallback should skip malformed lines but report the count discrepancy; silent
  skipping is the same class of bug.
