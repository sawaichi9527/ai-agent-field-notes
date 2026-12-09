# Case: every gate said pass, and four slides were visually broken

**Tool:** DSH + the `ppt-master` skill (SVG → native PPTX pipeline) · **Deliverable:** a 8-page
research deck filled into a corporate brand template · **OS:** Windows 10 · **Date:** 2026-12-09
**Full write-up:** [`write-up.md`](write-up.md) (Chinese, with the numbers and the ordering of the
failed hypotheses)
**Probe:** [`tools/win/probe-pptx-sptree.py`](../../tools/win/probe-pptx-sptree.py)

## Symptom

The user's message was one sentence: *pages 3–6 are all wrong, and page 6 even overlaps the
template's suggested-content background.*

Nothing in the toolchain had complained. The build ended with:

```
[POSTFLIGHT] status=passed-with-warnings quality_gate=stale slides=8 warning_categories=1
[POSTFLIGHT][WARNING] unsafe_exported_font_faces=3
Round-trip export summary: output_pages=8 passthrough=0 cloned_passthrough=0 patched=1 rebuilt=7
```

and the SVG quality checker returned `Total files: 8 · Fully passed: 8 (100%) · With errors: 0`.
Rasterising four pages showed three distinct defects that **no** gate was looking at:

| What the user saw | What it was |
|---|---|
| a grey arrow and a red bar floating in the bottom-left corner, attached to nothing | 6 `p:cxnSp` connectors sitting at the **template source slide's** coordinates |
| a red rule struck through the middle of a 32 pt heading | a decorative rule positioned for a 1-line heading, reused under a 2-line heading |
| page 6's red footnote running into the dotted background art | footnote frame wider than the safe area of the brand background |

## Root cause #1 — a merge step that remaps one shape class and skips another

The export path merges the authored SVG onto a template slide. Every element arrives with
`data-pptx-frame` (authoritative geometry) and lives inside a `<g data-pptx-object="group">`.
Dumping the slide's shape tree showed the group is **identity-mapped**
(`off == chOff == chExt == ext`), and inside it:

```
<grpSp> '组合 5' off=(541.79,215.44) chOff=(541.79,215.44)
  <sp>    '文本框 17'      off=(737.66,216.58)  ext=(367.34,74.32)   ← correct
  <cxnSp> '直接连接符 18'  off=(277.54,472.73)  ext=(179.68,0)       ← wrong
  <cxnSp> '直接连接符 20'  off=(266.22,581.29)  ext=(0,61.4)         ← wrong
  <cxnSp> '直接箭头连接符 22' off=(185.07,478.15) ext=(81.15,55.41)  ← wrong
  <cxnSp> '直接箭头连接符 23' off=(185.07,579.11) ext=(70.18,60.64)  ← wrong
```

Three facts localised it:

1. **`ext` was right and `off` was wrong, for every connector.** Size correct, position wrong is a
   *coordinate space* problem, not a geometry problem (see
   [playbook 0032](../../playbooks/0032-right-size-wrong-position-is-a-coordinate-space.md)).
2. **The displacement is a per-group constant**: all four connectors in `组合 5` were off by exactly
   `(−471.44, +257.29)`; a different group was off by `(−59.59, +100.20)`; a third by
   `(+283.79, −120.39)`. A constant shared by siblings is a container offset, not per-shape maths.
3. **The wrong numbers are the template's own numbers.** `(277.54, 472.73)` is where that connector
   sits *on the template source slide*. The merge step recomputed the `p:sp` children from the source
   `chOff` baseline into the new one, and **silently skipped `p:cxnSp`** — so connectors kept source
   coordinates while the group was rewritten to identity mapping.

## Root cause #2 — the imported deck contained the template's own instructions

Page 7 was imported from template source slide 4. That source slide is the template author's
**style guide**: three PNGs (the ribbon with 檢視 → 投影片母版 highlighted, the master-view thumbnail
pane, and the master view with a red arrow pointing at the footer `‹#›/N` placeholder) and a title
that literally read `主標題-字型大小30-36` ("main title — font size 30-36"). The extractor treated
those instructional screenshots as content, so they survived into the deliverable.

## Root cause #3 — the SVG `text y` is not the rendered baseline

The decorative rule sat at `y=215.44` above a title box that started at `216.58`, which looks safe:
8 pt of clearance to the box. But the 32 pt heading's glyphs actually occupied `y≈224–296` after
conversion, so the rule landed across the letters. The frame arithmetic is not the render; only the
raster is.

## The fix that shipped

- **Do not patch the library** (it lives outside the workspace and is shared by every deck). Instead
  remove the exotic shape class: all 24 decorative connectors were re-authored as plain shapes — a
  2 pt filled `rect` for each rule, and a closed 7-point polygon for each arrowhead — which travel
  the same code path as the text boxes that were already provably correct.
- Rebuild, then **verify with the same dump**: `p:cxnSp` count per slide 6 → 0, and each replaced
  shape within **≤ 1.0 pt** of its authored `data-pptx-frame`; slides 1/2/7/8 diffed to **zero**
  geometry changes.
- Rebuild page 7 as real content (two sections × three rows + a sourced footnote) and drop the three
  screenshots; packaged media pruned 7 → 4.
- Move every decorative rule into the gap between heading and subtitle, and shorten the page-6
  footnote so it clears the background art.
- Delete 36 stale build artifacts (18 `.pptx` + 18 `.report.json`).

## What the gates were actually checking

`quality_gate=stale` was the tell that the gate had not run against this build at all. When it was
run, it reported **9/9 passed, 0 warnings, 0 errors** — for a deck whose pages 3–6 were visibly
wrong at the time. The checker parses SVG and counts provenance categories; it never rasterises, so
displacement and overlap are outside its model. Its pass is a statement about XML, not about a page
(see [playbook 0031](../../playbooks/0031-a-passing-validator-is-not-a-rendered-page.md)).

## Cost, honestly

Roughly two hours went into reading the converter's internals before the cheap bypass was tried. The
diagnosis that actually paid off took one dump. And the work was split across two agents editing the
**same four SVGs**, which produced exactly one clobbered fix — the connector that had been converted
to a `rect` was reverted to a `connector` by the other agent and had to be re-fixed
([playbook 0034](../../playbooks/0034-two-agents-on-one-deliverable-need-disjoint-files.md)).
