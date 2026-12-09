# Playbook 0034 — Two agents on one deliverable need disjoint files

**Applies to:** orchestrating more than one agent (or more than one turn of the same agent) over a
single artifact: a deck, a document, a page, a config set.
**Answers:** why a defect you already fixed comes back, and how to split work so parallel progress
does not subtract.

This is a method note from
[`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/).

## The claim

Two agents "fixing different things" in **the same files** do not compose. They last-write-win, and
the failure is silent: no error, no conflict marker, just a regression with no author.

In the case, one agent converted 24 decorative connectors into plain shapes (the fix for the
displacement), while a second agent was rewriting layout in the **same four SVG files**. The second
agent re-emitted one decoration back to `connector` form; the first agent detected it and re-fixed
it. Had that not been noticed, the shipped deck would have carried the original bug on one slide
while every gate said pass.

The user-visible symptom of this failure mode is specific: **a fix you verified "reappears", and the
file's mtime moved without you.**

## Split by file, or by an exclusive attribute layer

Ordered from safest to riskiest:

1. **Different files per agent.** Give each agent its own files and one owner per file. Also hand the
   shared *derived* artifacts (exports, reports) to exactly one agent — parallel builds racing over
   the same output directory is the same bug one level up.
2. **Different attribute layers within a file, declared explicitly.** If two agents must touch one
   file, state the boundary as an invariant they can check
   ("you own `<text>` and text boxes; you must not touch any `data-pptx-object="connector"` block").
   This works only if both sides *re-read the file immediately before writing* and everyone edits by
   targeted replacement, never by whole-file rewrite.
3. **Sequence instead of parallelise.** When the boundary is fuzzy, make the riskier edit land first
   and tell the second agent to build on the result. Slower, and still cheaper than a silent revert.

## Rules that survive this case

- **Write scopes are advisory, not locks.** The task board will happily let two owners declare the
  same scope and warn nobody twice; the enforcement is yours.
- **A whole-file rewrite is a merge weapon.** Batch scripts that regenerate a file from a model of it
  will silently discard another agent's edits. Prefer targeted replacements; if you must rewrite,
  do it while holding the file exclusively.
- **Re-read before you write.** Every edit call should be preceded by a read of the current content,
  not of the content you remember.
- **Assert the invariant the other agent is responsible for, at the end.** After the merge, verify
  both properties in one pass — here: `connector` occurrences == 0 *and* the layout numbers changed.
  A single acceptance test covering both scopes catches the clobber without needing attribution.
- **One builder.** If the pipeline emits a timestamped artifact per run, exactly one agent runs it;
  everyone else consumes the result. Two builds produce two "latest" files and an ambiguous review.
- **When a delegated agent dies mid-edit, inspect the files before re-dispatching.** A failed agent
  can leave a half-applied state that looks like a fresh starting point. Here the "failed" agent had
  in fact completed most of its edits, which is why its failure message ("left no closing message")
  was misleading about the state on disk.

## Evidence

- [`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/) —
  the reverted `connector`, and what the acceptance test after the merge had to assert
- [`playbooks/0004-separate-correlated-causes.md`](0004-separate-correlated-causes.md) — the
  measurement counterpart: one owner per variable also keeps the *evidence* attributable

## Limits

- For a two-minute edit, coordination costs more than it saves; this matters when edits are large,
  slow, or blind to each other (separate agent contexts that cannot see each other's intent).
- Disjoint files still share **semantics**. Two agents can produce individually valid pages that
  disagree in style or numbers; a final consistency pass over the whole artifact is still required.
- This is about write conflicts, not about correctness: no scoping discipline detects an agent that
  confidently writes the wrong thing into a file it exclusively owns.
