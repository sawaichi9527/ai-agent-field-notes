# Case: a command deny rule is not a credential boundary

**Tool:** hermes-agent + a cloud SaaS CLI · **OS:** Ubuntu · **Date:** 2026-12-13

## Symptom

A worker profile was forbidden from using a cloud CLI via `approvals.deny` (for example
`saas-cli*`). The deny rule matched the CLI name — but the worker could still reach the same
API with `python -c`, `curl`, or the CLI's absolute path. The rule gave a false sense of
isolation.

## What was measured

| Question | Answer |
|---|---|
| Does the deny match the bare command? | Yes |
| Does it match the absolute path? | Only if a second pattern (`*/saas-cli*`) exists |
| Can the worker call the API another way? | Yes — any HTTP client with the same token |
| Where are the credentials? | In the user's home (`~/.saas-cli`) and the OS keychain; every process of that Unix user can read them |
| Are the credentials scoped per profile? | No — all profiles share the same OS user |

## Root cause

The deny rule is a **command-string floor**, not an authorization boundary. The real
boundary is the pair:

1. **Credential isolation** — the worker cannot obtain a token.
2. **Egress control** — the worker cannot reach the SaaS API even with a token.

Command deny, toolset removal, and skill removal are defense-in-depth only.

## What actually isolates

| Layer | Minimum viable | Stronger |
|---|---|---|
| Credentials | separate Unix user/container without `~/.saas-cli` or keychain access | credential broker that only the gateway/front agent can call |
| Network | egress allowlist (deny SaaS domains, allow inference/search endpoints) | per-workload network namespace / container policy |
| App | least-privilege scopes, IP allowlist, token rotation, audit | separate app per agent, separate workspace |
| Audit | log outbound DNS/SNI and API calls; alert on worker → SaaS | centralized audit + anomaly detection |

Start with **audit mode** (log, do not block), then enforce deny-by-default. Do not rely on
command matching.

## Reproduce

```bash
# as the worker profile, with the deny rule installed
saas-cli --help                          # blocked
/home/<user>/.local/bin/saas-cli --help  # may pass unless */saas-cli* is denied
python3 -c 'import urllib.request; ...'  # not covered by a CLI rule at all
```

## Applies to

Any local agent fleet that shares one OS user. The general rule: **if the worker shares the
user's home and network, a command deny is a guardrail, not a boundary.**
