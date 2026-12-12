# Playbook 0031 — A command deny is not a boundary; isolate credentials and egress

**Applies to:** local agent fleets where one OS user runs multiple profiles/workers and
some workers must not call a cloud SaaS.
**Answers:** "I denied the CLI, why can the worker still call the API?"

## Why command deny is insufficient

`approvals.deny` matches a command string. It does not stop:

- the same CLI at an absolute path (`~/.local/bin/<cli>`);
- an HTTP client (`curl`, `python -c`, a library);
- a script that imports the provider SDK.

If the worker shares the user's home and network, it also shares the credentials.

## The two real controls

| Control | Minimum viable | Stronger |
|---|---|---|
| Credentials | separate Unix user/container without the CLI home/keychain | credential broker only the front agent can call |
| Egress | allowlist inference/search endpoints; deny SaaS domains | per-workload network namespace/container policy |

Add app-side least privilege (scopes, IP allowlist, token rotation) and audit.

## Rollout

1. **Audit** — log outbound DNS/SNI and API calls per process/cgroup; do not block yet.
2. **Discover** — list every destination the workers legitimately need (inference, search).
3. **Enforce** — deny-by-default; allow the discovered destinations; deny the SaaS domains.
4. **Isolate** — move the front agent's credentials out of the worker's reach (user/container/broker).
5. **Verify** — run the same bypass attempts; they should fail at credentials or network,
   not just at the command string.

## Detection

```bash
# what is the worker actually connecting to?
ss -tpn | grep <worker-pid>
# DNS/SNI logs, or a local proxy log
```

## Anti-patterns

- ❌ treating `approvals.deny` as a security boundary
- ❌ sharing one OS user and believing toolset removal is isolation
- ❌ blocking a domain before auditing legitimate dependencies
- ❌ a second agent (personal assistant bot) sharing the front agent's credentials/workspace

## Checklist

- [ ] workers cannot read the SaaS token/keychain
- [ ] workers cannot resolve/reach the SaaS domains (or only through an allowlisted proxy)
- [ ] front agent has least-privilege scopes and a separate app
- [ ] external/personal bots have separate credentials and no access to internal folders
- [ ] audit exists for both the front agent and the external bot
