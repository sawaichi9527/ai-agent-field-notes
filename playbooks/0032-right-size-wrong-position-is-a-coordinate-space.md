# Playbook 0032 — Right size, wrong position means a coordinate space, not a geometry

**Applies to:** any converter that places shapes into a container with its own transform — SVG→PPTX,
SVG→PDF, Figma/Draw.io exports, canvas widget hierarchies.
**Answers:** given an object that renders in the wrong place, how to decide in one dump whether the
bug is in geometry computation or in the coordinate space that was applied to it.

This is the method behind
[`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/).

## The claim

`off` (position) and `ext` (size) are computed by different concerns. If `ext` matches the authored
frame and only `off` is wrong, **the geometry was computed correctly and something applied the wrong
coordinate space.** Do not read the path/geometry code — read the container chain.

In the case, every connector had the right `ext` and a wildly wrong `off`. That single fact removed
the entire "the path parser is mis-reading the `d` attribute" hypothesis branch, which is where the
first two hours had gone.

## The three questions, in order

1. **Is `ext` right and only `off` wrong?**

   ```
   <sp>    '文本框 17'      off=(737.66,216.58)  ext=(367.34,74.32)   correct
   <cxnSp> '直接连接符 18'  off=(277.54,472.73)  ext=(179.68,0)       off wrong, ext right
   ```

   Right `ext` + wrong `off` → coordinate space. Wrong `ext` too → geometry/size computation.

2. **Is the container identity-mapped, and do siblings share one delta?**

   ```
   <grpSp> '组合 5' off=(541.79,215.44) chOff=(541.79,215.44) chExt=(585.21,172.14) ext=(585.21,172.14)
   ```

   `off == chOff` and `ext == chExt` means the group is identity-mapped: a child's own `off` is
   supposed to *already* be the absolute coordinate. And the four broken children were all off by
   exactly `(−471.44, +257.29)` — one constant for all siblings. A shared constant is a container
   offset; per-shape maths never produces identical deltas.

3. **Are the wrong numbers someone else's numbers?**

   This is the question that actually settled it, and it is free. The suffixed `off` value
   `(277.54, 472.73)` is where that connector sits **on the template source slide**. So the merge
   step had recomputed the `p:sp` children from the source `chOff` baseline into the new one and
   **skipped `p:cxnSp`**: connectors kept source coordinates while the group was rewritten to
   identity mapping.

   > Whenever converted numbers look arbitrary, compare them against the *previous* environment's
   > numbers before reading any code. "These are the source's coordinates" collapses the search in
   > one comparison.

## Rules that survive this case

- **Classify first: size vs position.** It is one line of output and it halves the search space.
- **A constant delta across siblings is a container offset.** Never per-shape arithmetic.
- **Dump the container chain with numbers, not names.** `off/ext/chOff/chExt` in one tree
  (`tools/win/probe-pptx-sptree.py`) makes identity mapping and missing remaps visible at a glance.
- **A remap step that handles "shapes" may not handle every shape class.** Connectors, groups,
  pictures, text frames often go through separate code paths. Assert on the class you care about
  (`--only cxnSp`, `--summary`) before and after.
- **The cheapest fix is usually to stop using the exotic class.** These decorative connectors did not
  need to be connectors: a 2 pt filled `rect` and a closed 7-point polygon travel the same path as
  the text boxes that were provably correct. That beat patching a shared library, and it was
  verifiable with the same dump (≤ 1.0 pt against the authored frame).
- **Prove the blast radius is zero.** After the fix, slides the change should not touch diffed to
  zero geometry changes; that is what makes a workaround safe to ship.

## Evidence

- [`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/) —
  the before/after shape trees, the three per-group deltas, and the "these are the source's numbers"
  comparison
- [`tools/win/probe-pptx-sptree.py`](../tools/win/probe-pptx-sptree.py) — `off/ext/chOff/chExt` per
  shape, in points, with `--only` and `--summary`

## Limits

- Assumes the object model distinguishes position from size (OOXML, CSS box model, most scene
  graphs). On systems where a single transform matrix carries both, decompose it first.
- "Wrong position, right size" also happens when a *clipping/offset parent* is at fault
  (`overflow:hidden`, viewport offsets); the container chain answers that too, but the fix is
  structural rather than a shape-class swap.
- Converting a connector to a plain shape loses PowerPoint's connector semantics: endpoints no
  longer snap or reflow when boxes move. Acceptable for decoration, not for diagrams meant to be
  edited.
