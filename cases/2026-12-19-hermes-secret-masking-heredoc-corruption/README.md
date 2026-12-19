# Case: a file written by the agent through a shell heredoc comes back corrupted by secret masking

**Tool:** hermes-agent v1.0.7 (multi-profile, secret masking) · **OS:** Ubuntu · **Date:** 2026-12-19

## Symptom

An agent wrote a script file whose content contained `XXX_KEY=<value>`-shaped lines, using a bash
heredoc (or `echo`). The write command reported no error, but the file on disk did not match the
intent: command substitutions (`$(...)`) had been replaced by `***`, and a regex capture group
(`(.*)`) embedded in the same content was eaten. The corruption is silent — it shows up only when
the written file is read back and its bytes no longer parse or run as intended.

## What was measured

| Question | Answer |
|---|---|
| Did the write command fail? | No error was reported; the corruption is silent |
| Which content is affected? | Lines matching secret-shaped patterns (`*_KEY=<value>`, tokens) inside heredoc/echo writes |
| What happened to `$(...)` inside such content? | Replaced by `***` |
| What happened to a regex `(.*)` in such content? | Consumed by the masking pattern |
| Is the corruption in the file or only in the display? | In the file — reading it back (`cat`/`grep`) shows the masked bytes |
| Does the same content survive another write route? | Yes — writing through the agent's file-write tool, or Python, kept the content intact |

## Root cause

The agent execution layer masks secret-shaped content in command strings before they travel through
the shell. The masking is value-oriented (`KEY=<value>` → `KEY=***`), but it also rewrites other
secret-shaped fragments inside the same heredoc: command substitutions become `***`, and greedy
regex fragments like `(.*)` get consumed. An agent that writes config or smoke-test scripts through
`cat <<'EOF'` therefore ships a file that no longer means what it was meant to mean — with no error
anywhere in the pipeline.

## Reproduce

```bash
# content contains a KEY assignment, a $() substitution and a regex fragment
cat > /tmp/mask-probe.sh <<'EOF'
MY_API_KEY=${HOME}
pattern="(.*)"
EOF
# read the bytes back: substitutions/masks are present instead of the originals
grep -n 'MY_API_KEY\|pattern' /tmp/mask-probe.sh
```

## Fix

- Write files through the agent's file-write tool or Python (`open().write()`), **not** bash
  heredoc/echo, whenever the content contains `*_KEY=<value>`-shaped lines.
- When parsing env-style files from the agent, prefer Python `line.split("=")` over shell text munging.
- After any shell-based write, verify the bytes (`grep`/`diff` against the intent) before trusting
  the file in a later step.

## Applies to

Any agent whose execution layer masks secrets in command strings. The general rule: **the agent's
output filter is part of the write path** — content that travels through the shell can be rewritten
silently; route secret-shaped content through a non-shell writer, and verify what was written.