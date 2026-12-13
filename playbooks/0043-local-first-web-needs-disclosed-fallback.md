# Playbook 0043 — Local-first web needs a disclosed fallback and a role boundary

**Applies to:** agents configured with a local SearXNG/Firecrawl (or equivalent) and a cloud/keyless
fallback ring.

**Answers:** "How do I know the agent actually used my local service?" and "What should happen when
the local service is down?"

## Policy that works

1. **Local is primary**:
   ```yaml
   web:
     search_backend: searxng
     extract_backend: firecrawl
     keyless_fallback: true
     keyless_rescue: true
   ```
2. **Fallback is allowed but must be visible.** Require every answer to carry a source label:
   ```text
   search_source: local:searxng
   search_source: local:firecrawl
   search_source: fallback:keyless (exa)
   search_source: cloud:...
   ```
3. **Fail loud, not silent.** The tool result should preserve `rescued_from` / `backend_error` so the
   model can explain the fallback.
4. **Give the capability only to roles that need it.** Research, writing and build roles may need
   web access; routing/governance roles should not browse. Remove both the web plugins and the `web`
   toolset for the latter, and record that browser/terminal are still a residual egress path.

## Evidence

- Stopping SearXNG produced a disclosed fallback: `fallback:keyless (exa)` plus
  `Connection refused`; restoring SearXNG returned to `local:searxng`.
- A strict no-fallback policy made normal local outages look like tool failures, so fallback was
  restored on purpose.
- A profile-level tool test, not just a service health check, is the proof that the intended engine
  was used.

## Limits

- A SOUL/prompt rule is not a transport guarantee; if the label must be mechanical, post-process the
  tool result or add a source field in the tool envelope.
- Disabling the web toolset is not a network sandbox; browser/terminal tools can still reach the
  network unless separately restricted.
