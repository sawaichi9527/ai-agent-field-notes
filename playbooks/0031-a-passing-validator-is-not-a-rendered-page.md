# Playbook 0031 — A passing validator is not a rendered page

**Applies to:** any agent pipeline that generates a visual artifact (PPTX/PDF/SVG/HTML) and then
"validates" it — quality gates, schema checks, round-trip reports, postflight summaries.
**Answers:** why a build can report 100% pass while a human sees broken pages, and what to run
instead before claiming the deliverable is done.

This is the method behind
[`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/).

## The claim

A validator that parses the source file answers questions about **structure**. A page is broken by
**geometry and overlap**. Those two sets barely intersect, so a green gate is not evidence of a
correct page — it is evidence about a different question.

Concretely, in one build these were all true at the same time:

```
[POSTFLIGHT] status=passed-with-warnings quality_gate=stale slides=8 warning_categories=1
svg_quality_checker: Total files: 8 · Fully passed: 8 (100%) · With errors: 0
```

and four of the eight pages had decorations displaced by up to 472 pt, a rule crossing a heading,
and a footnote over the background art. Every warning the gate emitted was about **font faces**.

## Read the gate's own vocabulary for what it cannot see

Three tells were already in the log and were read as routine noise:

| Line | What it actually says |
|---|---|
| `quality_gate=stale` | the gate did **not** run against this build; its verdict belongs to a previous one |
| `passed-with-warnings` + only `unsafe_exported_font_faces` | the gate found nothing to say about layout, because layout is not in its model |
| `rebuilt=7` / `patched=1` / `passthrough=0` | almost every page went through the risky path — a number to react to, not to skim |

A gate that only ever warns about fonts is a gate that never looked at anything else.

## Rules that survive this case

- **Rasterise every page you changed, at reading size, and look at it.** Not a thumbnail grid. The
  defects in this case (a 472 pt displacement, a 2 pt rule through 32 pt type) are invisible at
  contact-sheet scale and obvious at page scale.
- **A gate's pass is scoped to what it parses.** Write down what class of defect it covers *before*
  quoting it as evidence. "9/9 passed" was true and irrelevant.
- **`quality_gate=stale` is a failure, not a warning.** Treat any status word containing
  stale/skipped/cached as "no verdict" and re-run or rasterise.
- **Count the artifact, don't trust the summary.** `p:cxnSp` per slide, media parts in the package,
  page count — these are cheap, exact, and directly falsifiable
  (`tools/win/probe-pptx-sptree.py --summary`).
- **A visual bug survives a rebuild unless you assert on it.** After the fix, the acceptance test was
  the same dump showing `cxnSp` 6 → 0 per slide and every replaced shape within ≤ 1.0 pt of its
  authored frame — not "it looks better now".
- **Renderer ≠ authoring coordinate system.** Arithmetic on the source's own coordinates
  (`text y=215.44` above a box starting at `216.58`) predicted clearance; the raster showed the rule
  across the heading. Only the raster is evidence.

## The cheap checklist before saying "done"

1. How many pages did the build actually rebuild? If more than zero, render those pages.
2. Does the gate's warning list mention layout/geometry/overlap at all — or only fonts and metadata?
3. Does the package still contain artifacts that should be gone (screenshots, placeholder media)?
   Media count is a one-line assertion.
4. Did you verify the *specific* defect you fixed, with a number, after the rebuild?

## Evidence

- [`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/) —
  the exact gate lines, the shape tree before/after, and the three defect classes
- [`tools/win/probe-pptx-sptree.py`](../tools/win/probe-pptx-sptree.py) — the count/tree assertion
  used as the acceptance test

## Limits

- Rasterising is not a full visual review either: a page can rasterise "fine" and still be wrong for
  the audience (wrong emphasis, unreadable contrast on a busy background). A human or a second look
  is still required for taste.
- This playbook says *verify the artifact*; it does not say the validator is worthless. The
  validator was right about the fonts, and that warning was real.
