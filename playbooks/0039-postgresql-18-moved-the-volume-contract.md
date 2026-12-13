# Playbook 0039 — PostgreSQL 18 moved the volume contract, not just the image tag

**Applies to:** Docker/Compose PostgreSQL + pgvector upgrades from `pg17` to `pg18` images.
First-hand on `pgvector/pgvector:0.8.7-pg18-trixie`.
**Answers:** the container restarts forever although the compose file only changed the image tag;
the log says there is PostgreSQL data in `/var/lib/postgresql/data`.

## Symptom

A fresh empty volume is mounted at the old path:

```yaml
volumes:
  - pgdata:/var/lib/postgresql/data
```

The PG18 entrypoint exits with a message shaped like:

```text
in 18+, these Docker images are configured to store database data in a format
which is compatible with pg_ctlcluster ...
there appears to be PostgreSQL data in: /var/lib/postgresql/data (unused mount/volume)
```

`docker inspect` shows `Restarting`, health `unhealthy`, and each retry writes the same message.

## Root cause

PG18 images use a **major-version-specific directory** under `/var/lib/postgresql/18/docker`.
Mounting the old child path makes the entrypoint treat the mount as an unused/legacy data directory
and refuse to start. This is a change in the **volume contract**, not a corrupt database and not a
bad image tag.

## Fix

Mount the parent, not the old child:

```yaml
volumes:
  - pgdata:/var/lib/postgresql
```

For a new deployment, remove/recreate the empty volume created with the wrong mount. For an existing
PG17 volume, do a **logical** `pg_dumpall` restore into a fresh PG18 volume; never copy physical
data files across major versions.

## Verification

1. `docker compose config` shows `/var/lib/postgresql` (the parent).
2. Container health becomes `healthy`; `pg_isready` succeeds.
3. `SELECT version()` reports 18.x; pgvector extension is present.
4. Table/row counts match the logical backup.
5. Only after verification, rename the old volume to `*-rollback`.

## Evidence

- `pgvector/pgvector:0.8.7-pg18-trixie` + `/var/lib/postgresql/data`: repeated restart loop.
- Same image + `/var/lib/postgresql`: healthy, PostgreSQL 18.7, pgvector 0.8.7.
- Migrations and importer then completed; `vector_dims` confirmed the expected dimension.

## Limits

- The exact subdirectory (`18/docker`) is image-version-specific; do not hardcode it in backups.
- The parent mount is the documented PG18 contract for these images; other PostgreSQL images may
  differ — read the image's entrypoint/README before copying the pattern.
- This does not address a pgvector dimension change; that is a separate migration (see 0030/0032).
