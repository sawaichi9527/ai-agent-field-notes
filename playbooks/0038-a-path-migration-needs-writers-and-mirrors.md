# Playbook 0038 — A path migration is done only when its writers and mirrors are updated

**Applies to:** any agent stack that moves a working directory, ledger, queue, registry, or
watchlist. First-hand on a Hermes/OPC multi-profile deployment, but the failure shape is generic.
**Answers:** "The new paths work, so why did background automation silently stop?" and "Why does a
search still return an old memory after I deleted it?"

## The failure shape

A migration is usually validated by **readers**: agents open the new path, docs point at it, a manual
command works. Three classes of writer are missed because they never complain:

1. **A no-agent/background writer** with the old path hardcoded. It runs on a schedule, fails after
   the old directory is archived, and its only symptom is a ledger/queue that stops growing.
2. **A default path** in a CLI/tool. The caller can pass the canonical path, but the fallback still
   points at the old copy. If both files are identical at migration time, the bug is invisible until
   someone updates only the canonical file.
3. **A generated registry/mirror** that maps logical entries to physical URIs. Deleting the target
   files does not update the registry; a later search can still resolve the stale entries.

## Step 1 — enumerate all consumers, not just readers

Search **active scripts, cron jobs, defaults, and generated state**:

```text
old-path strings in *.py/*.sh/*.json/*.yaml
DEFAULT_/BASE_DIR/fallback constants
no-agent/background jobs (they do not reread the new brief)
regenerated registries (URI maps, ledgers, queues)
```

Exclude archives, caches and state snapshots only after proving they are not executed.

## Step 2 — a default is a second source of truth

When a tool has both an explicit argument and a default, the default must be the canonical path.
Prefer making the caller pass it explicitly, but still fix the default. Test the **no-argument**
path, not only the documented invocation.

## Step 3 — test one real cycle and compare both paths

Do not declare the migration complete after `grep` is clean. Run the actual job/cycle and verify:

- the new state/ledger/queue file appears at the new path, with a fresh mtime
- the old path stays untouched (it should be archived/read-only)
- a single-item input still parses; a batch input still parses (see 0040)
- the count in the new ledger/queue is plausible

## Step 4 — deleting a mirror target requires deleting its mapping

For a registry/mirror, delete in this order:

1. delete the remote/actual file by its exact URI
2. remove the mapping entry from the registry (atomic write, `0600`)
3. list the target directory again (expect empty)
4. search by the old content; the deleted URI must not come back

A "deleted file" with a live mapping is not deleted from the system's point of view.

## Evidence

- A cron filter kept writing `pushed_items.json` / `auto_routing_pending.json` under the old
  workspace after the migration; the new cycle only exposed it when the old tree was archived.
- A watchlist matcher had a correct explicit path but an old `WATCHLIST_DEFAULT`; both files were
  identical at migration time.
- An OpenViking native-memory mirror retained four URI mappings after the memory files were
  rewritten/deleted; deleting the four files + registry entries and re-listing the directory
  produced `[]`.

## Limits

- Some "old path" hits are intentional history/negative examples; classify before bulk edit.
- A registry may be owned by a plugin with its own locking/atomicity rules; use its API, not a
  hand-written JSON write, when the plugin is running.
- If the old tree contains the only copy of data, archive it; do not delete it as part of the
  migration.
