# Playbook 0041 — Upgrade a self-hosted stack with pre/post tests and rollback tags

**Applies to:** Docker Compose stacks where the image tag is `latest` or a dependency is shared by
several services. First-hand on SearXNG, Redis, OpenViking, llama.cpp, pgvector and Firecrawl.

**Answers:** "The pull succeeded — is the service actually upgraded and still working?" and "How do
I get back if a new image is subtly wrong?"

## The mistake this prevents

A version label, a successful pull and a running container are three different claims. A stack can
be running the new image while the application path is broken, or be "up to date" because the
compose file still pins the old digest.

## Procedure

1. **Record the baseline** through the application path, not only `docker ps`:
   - HTTP status + one real search/scrape/embedding/chat request
   - DB counts, extension version, vector dimensions
   - container health and relevant logs
2. **Tag the old image before pulling**:
   ```bash
   docker tag searxng/searxng:latest searxng/searxng:pre-YYYYMMDD
   docker tag redis:alpine redis:alpine-pre-YYYYMMDD
   ```
3. **Pull the target explicitly**; do not assume `docker compose pull` updates a digest-pinned service.
   Verify the new image ID/tag and, for `latest`, resolve the remote digest first.
4. **Recreate only the service** (`--no-deps`) and wait for health.
5. **Repeat the same baseline tests** and compare. A passing `curl` is not enough if the application
   client uses a different SDK or request shape.
6. **Write down the rollback**: old tag + compose backup + DB dump path. For DBs, dump before the
   upgrade; for stateless services, the image tag is enough.

## Evidence

- SearXNG: HTML/JSON search returned 200 before and after; JSON result count was the useful regression signal.
- Redis: `PING` and a real Firecrawl `/v2/scrape` passed after the upgrade; the Firecrawl API route was the client-level test.
- llama.cpp: embeddings stayed 1024-d and identical; a long-prompt VLM request exposed a context/slot issue that a simple health check missed.
- pgvector: extension `0.8.7 -> 1.0.0` and a nearest-neighbor query were both required; the image tag alone was not evidence.

## Limits

- Do not infer a version from `latest`; use image labels, `BUILD_SHA`, or the application's own version output.
- A rollback tag is not a data rollback. Pair it with a DB dump for stateful services.
