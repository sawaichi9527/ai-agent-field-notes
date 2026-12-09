# Playbook 0033 — A deck extracted from a template carries the template's own instructions

**Applies to:** filling an authored template (PPTX/Keynote/ODP) with generated content — any pipeline
that imports a template *deck* rather than a bare layout/master.
**Answers:** why a finished slide contains screenshots of PowerPoint's own UI or a title that reads
like a spec (`主標題-字型大小30-36`), and how to inventory and remove that residue before authoring.

This is the method behind
[`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/).

## The claim

A brand template is usually shipped as a **deck**, and a deck contains the template author's working
pages: style guides, "how to set the footer" instructions, sample pages, examples of the master
view. An importer treats every page as a content page, so those instructions arrive as if they were
your content.

In the case, one page of the deliverable was the template's style guide: three PNGs (the ribbon with
**檢視 → 投影片母版** highlighted, the master-view thumbnail pane, and the master view with a red arrow
pointing at the footer `‹#›/N` placeholder) plus a title that literally read
`主標題-字型大小30-36` ("main title — font size 30-36"). The user's report was "page 6 overlaps the
template's suggested-content background"; the actual defect was a different page made entirely of
template instructions.

## Inventory before authoring, not after

Run this on the imported deck and look at every page you intend to reuse:

1. **Read each page's title text only.** Instruction titles announce themselves: font sizes, "母版",
   "樣式", "style", "how to", "xxx px", sample/example wording. A title that is a *specification* is
   not a title.
2. **Count pictures per page.** A content page in a text deck has 0–1 pictures. A page with 2–3
   same-sized pictures in a row is a screenshot panel; check what they are before authoring over it.
3. **Look for the master/footer vocabulary** in any text on the page: `‹#›`, `/N`, `母版`, `頁腳`,
   `頁碼`, `footer`, `slide number`. That is the template telling you how *it* is built — not content.
4. **Check the page count you are filling against the number of slots the template advertises.** A
   template with 4 SVG slots but 7 native pages has 3 pages of documentation inside it.

## Rules that survive this case

- **Distinguish "the template's structure" from "the template's instructions".** Layouts and masters
  are shared structure and must be preserved; instruction *pages* are content and must be replaced.
- **A picture that contains the application's own UI is never content.** Ribbon, menus, dialogs,
  thumbnail panes — these are screenshots of an editor, and shipping them is always wrong.
- **Replace the page, don't just hide the pictures.** Rebuild it as a real content page with a real
  title; otherwise you inherit an instruction title and a page shaped for a screenshot.
- **Assert removal by counting package parts.** Media went from 7 → 4 when the three screenshots were
  dropped; `pic` count on that slide went 3 → 0. Both are exact, cheap assertions.
- **Layout-inherited objects are not yours to edit.** Page-number text, logo, copyright live in
  layout objects; editing their content makes the round-trip fail with *"edits or deletes inherited
  object(s)"*. Change slide-local objects only, and keep inherited ones byte-identical — including
  such easily-missed attributes as an explicit `font-family` that the baseline carries.
- **A new page needs a declared address.** In a page-plan-driven pipeline, adding a page means an
  entry in the plan (source slide + SVG) **and** its per-page notes file, or the new page silently
  arrives without speaker notes.

## Evidence

- [`cases/2026-12-09-ppt-geometry-gate-green-render-broken/`](../cases/2026-12-09-ppt-geometry-gate-green-render-broken/) —
  what the three screenshots were, the instruction title, and the media-prune numbers
- [`playbooks/0024-dsh-import-a-deck-into-a-ppt-master-pack.md`](0024-dsh-import-a-deck-into-a-ppt-master-pack.md) —
  the import mechanics: which artifact each consumer gets, and why `/N` needs its own handling

## Limits

- Some templates ship an intentionally authored "example page" the user may want to keep as a visual
  reference; confirm with the user before deleting a page you merely *suspect* is documentation.
- Screenshot panels are sometimes the actual content (product walkthroughs). The rule is "UI
  screenshots of the *template tool* are never content", not "no screenshots".
- This playbook covers what an importer lets through. Preventing it at import time is better, but the
  importer is usually shared infrastructure — inventory at authoring time is the reliable gate.
