# Playbook 0042 — Test a v2 API through the agent client, not only with curl

**Applies to:** self-hosted API upgrades where the agent uses an SDK, and for any "v1 removed / v2
only" migration. First-hand on Firecrawl v2 and Hermes `web_extract`.

**Answers:** "The new endpoint works with curl, so why does the agent still fail?" and "Why does the
client send fields the server no longer accepts?"

## Failure shape

The server's new route passes a direct request:

```text
POST /v2/scrape -> 200
```

But the agent's tool still fails:

```text
Unrecognized keys: "storeInCache", "maxAge"
```

The SDK/client library is still emitting v1-era cache fields. The server correctly rejects unknown
keys; the compatibility gap is in the client, not the endpoint.

## Procedure

1. Test the **agent tool**, not just the HTTP endpoint:
   ```bash
   hermes -p <profile> -z "Use web_extract on https://example.com and report the title."
   ```
2. If it fails, capture the exact validation error and the request shape from the client library or
   server logs.
3. Compare the client's payload to the v2 contract. For a self-hosted service, a minimal REST client
   may be safer than a vendor SDK that assumes the cloud schema.
4. Patch the provider/adapter, restart the process that caches the plugin, and repeat the same tool test.
5. Put this test in the update-check skill. A future `hermes update` can overwrite the patch.

## Evidence

- Hermes v1.0.3 + self-hosted Firecrawl v2: direct `/v2/scrape` 200, `web_extract` 400 with
  `storeInCache`/`maxAge`; a minimal self-hosted REST client fixed it.
- The first post-patch test still failed because the gateway had the old module cached; restarting
  the gateway before retesting was required.

## Limits

- Do not "fix" the server by accepting arbitrary unknown keys; that hides real contract drift.
- A cache hit can make a broken client look healthy. Use a fresh URL/query or clear the cache.
