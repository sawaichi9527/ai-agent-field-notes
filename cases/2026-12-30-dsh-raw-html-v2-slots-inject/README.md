# Case: Raw-HTML cards stop rendering after a DSH upgrade — the Slot registration silently skips, and the upstream fix is unmerged

**Tool:** DSH `0.3.0-rc.5` (bundled cordis `4.2.1`), profile `web`, pnpm 12.4.2 · **Plugin:** `dsh-raw-html` 0.6.0 (v1, removed) → `dsh-raw-html-v2` 0.8.0 (GitHub git dependency) · **OS:** Windows 10 (zh-TW) · **Date:** 2026-12-30
**Full write-up:** [`write-up.md`](write-up.md) (zh-TW, with the exact commands and the applied diff)

## Context

The VCP raw-HTML plugin v1 (`github:plolpl789/dsh-raw-html`) injects its rendering capability by patching
the web frontend bundle (a minified `case"html"` branch). Across DSH 0.3.0-rc.1…rc.5 the minifier's
variable names drift and the patch anchor misses, so v1 stopped rendering and was left disabled. The same
author ships v2 (`dsh-raw-html-v2`), which replaces the bundle patch with the official Slot API
(`conversation.chat.node` / `assistant-step`, priority −10) and reuses the v1 engine verbatim. The user
wanted v2 installed; dsh-market did not list it.

## What I measured before changing anything

- **Market absence is explainable.** The market plugin's catalog is
  `https://awesome-dsh-plugin.com/plugins.json` (named in `dshmarket`'s own `snapshot` script;
  `dshmarket.com` redirects to it). The live index carries 18,281 entries; under `plolpl789` only v1
  exists. v2's `package.json` says `"private": true`, so it is not on npm and an npm-driven index can
  never pick it up. GitHub-direct install is the documented route (v1 itself was installed that way).
- **The upstream knows about a break.** Repo issue #12 (open, 2026-11-29): "cards do not render under
  DSH 0.2.3: the slots service is not declared as injected, renderer registration is silently skipped".
  Its fix is PR #13 (open, unmerged, +10/−1 in `lib/client.js`). Master's last push predates both.
- **Master does not carry the fix.** `lib/client.js` 0.8.0 still reads
  `var slots = ctx && (ctx.get ? ctx.get('slots') : ctx.slots)` with no `exports.inject` anywhere.
- **The installed runtime decides applicability.** cordis 4.2.1 `src/reflect.ts`: the context proxy trap
  builds `cannot get property "X" without inject` for property access outside the fiber's inject scope,
  while `ReflectService.get(name)` returns **undefined** under the same condition. The plugin's guard
  `if (!slots || …) return` therefore converts a missing `inject` declaration into a **silent skip** —
  exactly issue #12's fingerprint. The plugin README's compatibility table stops at DSH 0.1.x; the
  "rc and alpha full version line" claim was never measured past 0.1.2-alpha.5.

## Root cause

Two stacked facts. (1) v1's integration point (a minified bundle anchor) is version-fragile — hence v2.
(2) v2's Slot registration depends on the cordis client context resolving the `slots` service; since
dsh 0.2.3 the client fiber resolves services by declared `inject`, and without `exports.inject = ['slots']`
`ctx.get('slots')` yields `undefined`, so registration is skipped without error. The upstream fix exists
but is unmerged, and the installed master is what pnpm fetches.

## Fix

1. Remove v1 (`remove_bundle` → exit 0, dependency and lockfile cleaned), install v2 from GitHub
   (`install_bundle github:plolpl789/dsh-raw-html-v2`) → enabled, `application: applied`, no warnings.
   The host layer hot-applies: the VCP protocol injection appears in the running session's system prompt
   without a restart.
2. Apply PR #13's two edits to the installed `node_modules/dsh-raw-html-v2/lib/client.js`:
   a try/catch fallback around the `slots` lookup, and `exports.inject = ['slots']` beside
   `exports.apply = apply`. Verify with `node --check` (OK).
3. Refresh the browser page (the client layer loads per page load). The composer's `</>` toggle defaults
   on; the trusted-mode shield badge appears bottom-right.

## Verification

| Check | Method | Result |
|---|---|---|
| Host layer | running session's system prompt carries the VCP protocol | injected this session, no restart |
| Syntax | `node --check lib/client.js` | OK |
| Client load | composer shows the `</> ON` button injected by `lib/client.js` | present after refresh |
| Render | screenshot: the VCP card renders as a styled card, not escaped source | rendered |
| Catalog | `plugins.json` search for `raw-html` | v1 only; v2 absent (expected, npm-private) |

## Lessons

- **The plugin's compatibility claim is a claim; the installed runtime is the oracle.** Read the bundled
  cordis's resolution rule (`reflect.ts`) to learn what your version does at the seam — the README table
  and the marketplace listing both omit.
- **Graceful degradation can be silent failure.** `if (!slots) return` is correct code hiding a missing
  inject declaration; the symptom is "installed + toggle visible + host protocol injected — yet nothing
  renders". Match the guard to the fingerprint before patching.
- **Marketplace absence ≠ install blocker.** Find the catalog's source of truth and the package's npm
  publish status; the git route is first-class and the profile dependency is the product.
- **Local patches to installed bundles die on update.** Record the PR and the line anchors so
  re-application after `pnpm` restores the store copy is mechanical.

Codified in [playbook 0058](../../playbooks/0058-a-silent-skip-is-an-inject-declaration.md).