# Playbook 0045 — Broad interest, narrow entity exclusions

**Applies to:** keyword watchlists, alert rules, notification routers, and any broad
topic filter that feeds a costly downstream action.
**Answers:** "the topic keyword is right, but this particular item is noise — why do I still
get a deep report/push?" and "how do I exclude one entity without breaking the topic?"

## Symptom

A broad `mcp` keyword matches every MCP item. One item (a bank's MCP server) was not
wanted even though the topic is. Adding `mcp` to a negative list would suppress all MCP
work. A hand-edited negative entry using `entity`/`pattern` fields did not take effect
because the matcher only read `terms`.

## Decision table

| Need | Use |
|---|---|
| Broad topic recall | positive watchlist, keyword/regex |
| Reject one entity after recall | negative entity list, applied **after** positive match |
| Reject an entire topic | do not use the negative entity list; change/disable the topic |
| One-off stop of an already-running job | explicit stop/block, not the negative list |
| Legacy/manual entry | accept aliases and normalize to canonical schema |

## Shape

```text
candidate
  → positive topic keywords (broad)
  → negative entity terms + URL patterns (narrow)
  → matched / excluded / unmatched
  → expensive action only for matched
```

Entity entry:

```json
{
  "id": "bank-mcp-server",
  "label": "Bank MCP server",
  "terms": ["bank mcp", "bank-mcp", "nu-mcp.bank.example"],
  "url_patterns": ["nu-mcp.bank.example"],
  "topic_ids": [],
  "active": true
}
```

Do not put `mcp` in the negative entry. Scope by entity/title/URL, not by the topic key.
If the entity is a security incident later, the negative list can be removed or the entry
narrowed; the exclusion is a preference, not a permanent technical truth.

## Verification

- The excluded item remains excluded while another item with the same positive keyword
  still matches.
- Keep the count invariant explicit:

```text
matched + excluded_count + unmatched_count == total_count
```

- Normalize hand-edited aliases (`entity`/`pattern`) before matching; otherwise a manually
  entered exclusion silently does nothing.
- Test that an unrelated item for the same brand is not swept in by an over-broad term
  (`bank` versus `bank mcp`).

## Anti-patterns

- ❌ adding the topic keyword (`mcp`) to the negative list
- ❌ treating negative entries as a hard security boundary; they are presentation
  preferences
- ❌ changing worker/orchestrator execution to implement a display preference
- ❌ silently ignoring a hand-edited schema mismatch

## Checklist

- [ ] positive list remains broad
- [ ] negative entry is entity-level, not topic-level
- [ ] exclusions are applied after positive matching and before any expensive action
- [ ] excluded items do not enter fallback value paths
- [ ] counts prove no item was lost
- [ ] at least one adjacent item for the same brand is tested
