# Playbook 0058 — A silently skipped registration is an inject-declaration question; the installed runtime is the oracle

**Applies to:** DSH/cordis client plugins whose feature does nothing while every layer reports healthy
(plugin installed and enabled, host-side injection works, UI toggle renders) — and, by extension, any
plugin that "gracefully degrades" when a service is missing. Also to deciding whether an upstream fix
(open PR / issue) applies to your exact host version, and to installing plugins the marketplace does not
list.
**Answers:** how to prove which resolution rule your runtime actually implements, how to patch an installed
bundle without forking, how to verify a client-layer plugin end to end, and how to read marketplace
absence.

This is the method behind
[`cases/2026-12-30-dsh-raw-html-v2-slots-inject/`](../cases/2026-12-30-dsh-raw-html-v2-slots-inject/).

## Read the installed runtime, not the plugin's claims

1. A plugin's compatibility table and a marketplace listing are both omissions by construction: the first
   only lists what the author measured, the second only what a curator added. Neither tells you what your
   version does at the seam the plugin hooks.
2. Find the seam in the installed package's source. Here: the bundled `@deepseek-ai/cordis`'s
   `src/reflect.ts` — the context proxy trap throws `cannot get property "<name>" without inject` for
   property access outside the fiber's inject scope, while `ReflectService.get(name)` returns
   **undefined** for the same condition. That single asymmetry decides the failure mode: a plugin guard
   like `if (!slots || …) return` turns a missing declaration into a silent skip, not a crash.
3. Only then is the plugin's own issue tracker informative: match the symptom (issue #12) and check whether
   its fix landed on the branch you install (master here did not carry it; the PR was open).

## Patch the installed bundle, and record the patch

1. Prefer the upstream fix's exact edits over an invented fix: apply the open PR's diff to the installed
   `node_modules/<pkg>/lib/client.js` (two edits here: a try/catch fallback around the service lookup and
   `exports.inject = ['slots']` next to `exports.apply`).
2. `node --check` the patched file; a client bundle is hand-maintained JS, one stray brace silences the
   whole plugin.
3. Record the PR number and the line anchors in the case so re-application after a plugin update is
   mechanical: pnpm restores the store copy and silently discards local edits on every update.

## Verify each layer separately; the toggle is not the render

1. Host layer: the plugin's protocol/config injection shows up in the running session (system prompt here)
   without a restart — `application: applied` from the plugin manager covers the host side only.
2. Client layer: the UI control the client bundle injects (the composer toggle button here) appears after
   a page refresh; its presence proves the bundle loaded and ran `apply`.
3. Render layer: only a real rendered artifact (a card, not source text) proves the registration path
   completed. Keep the screenshot of the rendered card as the artifact.
4. Console: the absence of the runtime's own complaint (`cannot get property … without inject`, or the
   plugin's warn line) is the negative control.

## Marketplace absence is a catalog fact, not a blocker

1. Locate the catalog's source of truth — the market package's own scripts name it (here
   `awesome-dsh-plugin.com/plugins.json`, behind `dshmarket.com`).
2. Check the package's publish status: npm `private: true` explains absence from an npm-driven index
   permanently; a curated GitHub-only entry is possible but not guaranteed.
3. Install through the documented git route (`github:<owner>/<repo>`); the market UI is a convenience,
   the profile dependency is the product.