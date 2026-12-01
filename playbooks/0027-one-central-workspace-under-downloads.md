# Playbook 0027 — One central workspace under `~/Downloads/` for agent output

**Applies to:** any host running an agent that produces intermediate files locally — scripts,
raw dumps, scratch copies, and final deliverables.
**Answers:** how to keep the top of `~/Downloads/` clean by routing *everything* the agent makes
through a single `xxx-workspace/` directory with a fixed subdirectory layout and a
`space-rules.md` the agent reads instead of guessing.

## The problem

`~/Downloads/` fills up with loose files because nothing gives the agent a home for the stuff it
makes along the way. A finished deck lands next to a 56-file JSON dump, a one-off cleanup script,
a scratch PNG, and an old backup. None of it is wrong; there's just no convention, so the top level
becomes a pile.

The fix is not "clean more often." It is **one directory with one rule file**, so the agent always
knows where a thing belongs before it moves it.

## The pattern

Create a single working directory at the **top of `~/Downloads/`**:

```
~/Downloads/xxx-workspace/
```

`xxx` is a **host-specific prefix** — do not hardcode `hermes-workspace`. Pick the prefix that
identifies *this* host and purpose:

- On this freelancer machine it is `hermes-workspace` (the Hermes agent's scratch/output area).
- On a GB10 box doing the same job it would naturally be `gb10-workspace`.
- Any other host: `<host>-workspace`.

The directory name changes with the machine; the *structure inside it* does not.

### `space-rules.md` is the whole trick

Inside that directory, put **`space-rules.md`** — a short instruction file the agent reads on every
task that touches `~/Downloads/`. Instead of the agent inferring where to put files each time, the
rules are written once and followed. It documents each subdirectory's purpose (the table below) and
the operating rules. This one file is what turns "a folder of random stuff" into a workspace an
agent can maintain without being told twice.

Write it with **real absolute paths** (`/home/<user>/Downloads/xxx-workspace/...`), never `~/` or
relative names — the agent runs from a different cwd than you think.

## Subdirectory architecture

The standard set (add/remove freely; update `space-rules.md` when you do):

| Subdir | Holds | Example |
|---|---|---|
| `_archive/` | dead / obsolete files, pending deletion — **observe first, delete later** | duplicate dirs, expired backups |
| `input/` | raw files the user provides via Lark or directly | uploaded PDFs, source files |
| `output/` | final / semi-final deliverables | reports, decks, cleaned tables |
| `script/` | bash / python scripts the agent produces | `build_pptx.py`, `migrate.sh` |
| `data/` | raw API / scraped dumps (json / xml / html) | `gh_commits.json`, `ollama_releases.json` |
| `projects/` | full git repos you will reuse | `comfyui-gfx1151-rocm`, `forge`, `ai-agent-field-notes` |
| `bin/` | ready-made executable commands for the agent (tentative) | — |
| `tools/` | ready-made third-party tools for the agent (tentative) | — |
| `tmp/` | unclassifiable scratch | loose temporary files |
| `space-rules.md` | this file — the workspace's rulebook | — |

**Top-level principle:** the top of `~/Downloads/` holds *only* final deliverables the user will
actually copy and use (decks, reports, tables, images). Everything the agent makes along the way —
intermediate, temporary, raw-scraped, to-be-organized — goes into the matching subdir.

## How this relates to `~/workspace/`

Two different work areas on the same machine. Do not conflate them:

```
~/Downloads/xxx-workspace/      vs      ~/workspace/   (e.g. /home/eye/workspace/daily/)
```

- **`~/Downloads/xxx-workspace/`** is the machine's **general maintenance & output** area. It is
  where routine agent work lands: organizing, cleaning, generating a report, a data dump, a scratch
  script. It is somewhat ephemeral — things here get archived and deleted over time.

- **`~/workspace/`** is the machine's **purpose-built work area for ongoing project maintenance and
  development**. It has durable, structured subdirs (scripts / html / data / docs / diagrams /
  reports) for active project work that lives and grows over time.

Rule of thumb: **routine cleanup and one-off output → `~/Downloads/xxx-workspace/`; sustained
project development/maintenance → `~/workspace/`.** Git repos you will keep pushing go in
`~/Downloads/xxx-workspace/projects/` (including fresh clones and self-created projects).

## Operating rules (for the agent reading `space-rules.md`)

1. **Check relative-path references before moving anything.** Before moving a file a script
   references, `grep` for it. Moving `state.json` out of the top level while a script points at it
   breaks the path — unless you update the script or switch it to an absolute path.
2. **`_archive/` means "observe", not "delete now".** Move dead files in first; delete them only
   after confirmation. Never `rm` on your own.
3. **Final deliverables never go into `_archive/`.** Reports/decks the user keeps stay at the top
   level or in `output/`.
4. **Always write with real absolute paths** (`/home/<user>/Downloads/xxx-workspace/...`).
5. **Rules are mutable.** Add/remove subdirs as needed and update `space-rules.md` to match.

## Extension: when the directory holds *running services*

If you apply this pattern to a directory of live self-hosted services (e.g. `~/docker-stacks/`),
the rules change in one important way — **it is a service area, not a junk area**:

- **Active compose files and live data never move.** `docker-compose.yaml`, `app_data/`, `models/`,
  `config/` are what the service runs from. Only redundant `.bak-*` files and dated backups get
  archived.
- **Confirm what is running first** (`docker compose ls`) and check whether systemd manages it
  before moving anything.
- **Do not `tree` a huge live-data directory** — it prints tens of thousands of lines. Use
  `ls -lh` (depth 1) or `du -sh`.
- **Root-owned live data cannot always be moved** (docker dirs are often `root:root`). Leaving a
  stray `.bak` there is normal; do not `sudo` into service data for a 2 KB file.

See the same thinking codified as the `docker-stacks-organize` skill on the freelancer host.

## Why this is worth copying

The value is not the folder — it is the **one rule file the agent reads**. Once `space-rules.md`
exists, the top of `~/Downloads/` stays clean without anyone cleaning it, and a fresh clone or
self-created project has a home by convention rather than by accident. Copy the layout, adapt the
`xxx` prefix to the host, keep the interpretation rules (especially "observe before delete" and
"check relative paths") intact — those are the parts that prevent damage.

## Field hardening — two-node cluster, pinned repo, documented paths (GB10, 2026-12-01)

Applied verbatim on a two-node DGX Spark cluster (`spark-25d5` / `spark-8095`): one workspace per
node at `~/Downloads/gb10-workspace/`, one byte-identical `space-rules.md`. The recipe held; five
gaps appeared that the single-host version does not cover.

### 1. A pinned canonical repo must not move into `projects/`

The table routes "git repos you will keep pushing" to `projects/`. Here the repo is pinned by two
independent contracts: the service CLI is a symlink into it
(`/home/eye/bin/gb10 -> /home/eye/workspace/ai-gb10-cluster-runtime-manager/bin/gb10`), and the
repo's own `AGENTS.md` names the absolute path as canonical. Moving it breaks the CLI, the docs and
any running agent whose cwd assumes it.

Fix: leave the repo in place; put a **symlink** in `projects/`. Generalise — *if anything resolves
the repo's path (symlink, service unit, doc), `projects/` holds a pointer, not the repo.*

### 2. A documented path that moves must leave a compat symlink

Restore instructions recorded `~/_archieve/<recipe>/`, so moving that directory into
`_archive/` would have silently invalidated every restore path in the project docs.

Fix: move the content, `rmdir` the old shell, then `ln -s <new> <old>`. Both paths resolve, zero
doc edits, and the symlink can be retired later. Before moving any directory, grep for its
**absolute path** (not just the basename) across docs, scripts and service files. A symlink is
cheaper and safer than a documentation sweep.

### 3. One rule file, byte-identical, plus a node-difference table

Both nodes carry the same `space-rules.md` (checked by `sha256sum`). Per-node facts — node1 has no
repo, no service CLI, a populated `tools/`, and a different live bind target — go in a table
**inside** that file, not in a second per-node file. Two files drift; a table does not.

### 4. `bin/` and `tools/` are not "tentative" — pin them with a three-tier test

The layout table leaves both rows open. On a host that also runs services, the test is: *is it a
service, a reusable helper, or a one-off?*

| Tier | Location | Test |
|---|---|---|
| Service entrypoint | `~/bin` (outside the workspace) | starts or switches a resident service; part of the deploy contract |
| Reusable maintenance tool | `workspace/bin/` | you will invoke it again next month, and it talks to no service |
| One-off script | `workspace/script/` | written for one task; kept as evidence, not as a contract |
| Third-party binary | `workspace/tools/` | downloaded, not authored here (e.g. an `ffmpeg` tarball) |

Keep `~/bin` out of the cleanup list entirely — it is the one directory the pattern must never
relocate.

### 5. Moving a script does not move the mess it writes

A one-off script is often the thing that re-pollutes `~`. Ours wrote
`OUT="/home/eye/bench-${LABEL}-rerun.txt"`, which is why the root had five loose logs. Moving the
script to `script/` alone leaves the root dirty on the next run.

Fix: read the script's write paths **before or while** moving it, rewrite them to an absolute path
under `workspace/output/`, and confirm the target directory exists — the script does
`: >"$OUT"` and fails on a missing parent.

### Verification that made the move safe

- `sha256sum` every file before and after: 11/11 identical; the only intentional change was the
  script's `OUT` path, and its `bash -n` still passed.
- Prove the service contract still resolves: `~/bin/gb10 list` → rc=0.
- Resolve each documented path through its symlink (`ls -l ~/_archieve/<recipe>/<file>`).
- Confirm the live bind target is untouched: the `.env` line still names the same directory and its
  file count is unchanged.

A move is only done when the **contract paths** still resolve — checksums alone do not prove that.

