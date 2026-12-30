# DSH default PowerShell calls adapted to MSI 7.6.11 — the repo's UTF-8 wrapper belongs on the interactive-terminal seam only

- **Date**: 2026-12-26 (Asia/Taipei)
- **Environment**: DSH web GUI (local), profile `web` (`patchReload: live`), Windows 10 zh-TW (Big5, chcp 950)
- **Question**: `opencode-extension-packs` v2.6.7 retired its self-hosted PowerShell packages and moved to a
  semi-manual model (user installs the official MSI 7.6.11; the repo keeps only the UTF-8 wrapper, release
  `pwsh7-wrapper-v1`). Does opencode's `"shell"` → wrapper configuration apply to DSH?

## Findings

- **It applies — but only to DSH's interactive-terminal seam** (`terminal-controller` → PTY), the direct twin
  of opencode's `opencode.jsonc` `"shell"` entry. There the console is real: MSI 7.6.11 `-NoProfile` on a
  zh-TW Big5 console reports `[Console]::OutputEncoding` = 950/big5, while xterm.js decodes UTF-8 → the
  wrapper's `chcp 65001` + UTF-8 is exactly the fix. The wrapper inherits handles (no redirection), forwards
  argv quote-faithfully, passes exit codes through, and resolves `%ProgramFiles%\PowerShell\7\pwsh.exe` →
  PATH `pwsh` → exit 9009.
- **It does not apply to the non-interactive `pwsh` tool seam** (`pwsh-sandbox` → `dsh-pwsh-local`). That seam
  runs `pwsh -NoLogo -NoProfile -NonInteractive -Command <ENCODING_PREAMBLE + cmd>` with **piped** stdio:
  DSH already pins UTF-8 per command via `ENCODING_PREAMBLE`, and .NET's redirected-stdout default is UTF-8
  anyway (measured: the child pwsh reports `utf-8` in a pipe context; the repo's 950 measurement only occurs
  on a real console). A wrapper layer there would add a `chcp` subprocess and one process hop for zero
  benefit → `pwshPath` points directly at the MSI exe, which is also DSH's own first default resolution
  candidate (`dsh-pwsh-local/src/resolve.ts`).

## Actions

1. Installed wrapper v1 (5,632 B, SHA-256 `53B7E50F…4B97`, identical asset on GitHub and Forgejo) over the
   old 5,120 B build at `C:\workspace\bin\pwsh-utf8-wrapper.exe` (+ workspace copy).
2. Fast-forwarded the local repo clone to v2.6.7 (`989c89d`); wrapper source head `e206d2d`
   (Forgejo/local size delta 2805 vs 2870 B is LF vs CRLF only).
3. `cordis.patch.yml`: `pwsh-sandbox.pwshPath = C:/Program Files/PowerShell/7/pwsh.exe`;
   `terminal-controller.shell.path = C:/workspace/bin/pwsh-utf8-wrapper.exe`
   (name `PowerShell 7.6.11 (MSI, via pwsh-utf8-wrapper v1)`, `args: ["-NoLogo"]`). Hot-reloaded live.
4. Retired `C:\workspace\bin\pwsh7-7.6.10` and the long-dead `C:\workspace\bin\pwsh7` (7.4.6 mixed pack);
   `C:\workspace\bin` now holds only the wrapper. The 109 MB retired portable zip and the old install
   scripts (`install-pwsh7610.ps1`, `download-pwsh7.js`) were **deleted the same day on user instruction**
   (they had been kept as offline history; if ever needed again, the upstream Microsoft v7.6.10 release
   still serves `PowerShell-7.6.10-win-x64.zip` directly — only this repo's re-hosted release was deleted).

## Verification

- Wrapper standalone (piped context): 7.6.11 + MSI `PSHOME` + `utf-8`; CJK ok; argv fidelity ordinal-equal
  (spaces/quotes/backslashes/trailing backslash); exit code 42 passthrough; no chcp stdout pollution.
- `dsh --profile web --dump-config` shows both overrides; after the live reload a new tool call runs
  `C:\Program Files\PowerShell\7\pwsh.exe` (7.6.11), `where.exe pwsh` resolves to the same path, CJK/utf-8 ok.
- User-side: open a **new** sidebar terminal → 7.6.11 via the wrapper (already-open terminals keep the old
  process — same trap as the 2026-11-21 case).

Details: [`write-up.md`](write-up.md) (zh-TW); predecessor case:
[`../2026-11-21-dsh-portable-pwsh-terminal-win/`](../2026-11-21-dsh-portable-pwsh-terminal-win/write-up.md);
the "terminal is owned by the host service" conclusion there still stands.