# Case: A GitHub PAT in the agent's shell command was persisted in journald and syslog

**Tool:** DSH bash tool (`dsh-subprocess-local`) + systemd journald + rsyslog · **OS:** Ubuntu 24.04.5 LTS · **Date:** 2026-12-25/26
**Full write-up:** [`write-up.md`](write-up.md) (Chinese — exact log shapes, counts, audit commands, remediation order)
**Playbook:** [`playbooks/0053-a-command-line-is-a-persisted-log-line.md`](../../playbooks/0053-a-command-line-is-a-persisted-log-line.md)

## Symptom

The user pasted a fine-grained GitHub PAT into the session so the agent could fetch cases from this
field-notes repo. The agent ran the fetch as a normal tool command:

```bash
TOK="github_pat_<REDACTED>"; curl -s -H "Authorization: Bearer $TOK" \
  https://api.github.com/repos/<owner>/<repo>/contents/...
```

Later, the same token was still readable in `journalctl` and in `/var/log/syslog`, **across reboots**.
It had also been written to the agent's own session transcript when the user pasted it.

## Root cause

The DSH bash tool wraps each command in a **transient systemd scope**, and the command string is used
as the scope's **unit description**. systemd logs the description on start:

```
systemd[1]: Started dsh-subprocess-<id>.scope - /path/to/node .../runner.js -- bash -c "TOK=\"github_pat_<REDACTED>\"; curl -s -H \"Authorization: Bearer $TOK\" ..."
```

That line goes to journald (persistent across boots) and is forwarded by rsyslog to
`/var/log/syslog`. The token therefore lives in two system logs long after the command exits, plus the
agent's compressed session transcript (`~/.dsh/sessions/<project>/<session>/session.v4.jsonl.zstd`)
because the user typed it into the conversation. Separately, any secret in `argv` is readable from
`/proc/<pid>/cmdline` while the process runs (e.g. the DSH web URL's `?token=…` sits in the browser's
argv).

## Evidence

- `journalctl` total: **25 lines** carrying the 93-char `github_pat_…`, across boot -5 (6), -4 (3),
  -3 (2), -2 (14). The boot -2 occurrences span 10:35:26–13:33:17 UTC.
- `/var/log/syslog` (`syslog:adm 0640`): **25 lines** with the same token.
- Not in `~/.bash_history` or workspace files; the pnpm store hit for `github_pat_` is a **21-char
  synthetic test fixture** with JS interpolation (false positive).
- The token **is** in the compressed session transcript as part of the user's message. `grep` on the
  `.zstd` file sees nothing; decompress (`zstd -dc`) to audit it.
- The count is stable only after excluding the agent's own `dsh-subprocess` command lines: audit
  commands can contain the regex/string and inflate the count, and the command text itself is logged.

## Fix / remediation

1. **Rotate/revoke the token first** — every copy becomes worthless. (GitHub → Settings → Developer
   settings → Personal access tokens → Fine-grained tokens.)
2. **Stop putting secrets in `argv`.** Read from a mode-600 file, stdin, or a credential helper; for
   curl use `-H @<header-file>` or `--config`, for git a credential helper / `GIT_ASKPASS`. For agents,
   inject the secret read from outside the logged command, or have the command read a file itself.
3. **Then scrub** the copies you control (destructive; do it after rotation): journal
   (`journalctl --rotate` + targeted cleanup/removal of old files) and `/var/log/syslog` (including
   rotated files). Treat the session transcript as a third copy; deleting/replacing it may also be
   needed if the token was pasted into chat.
4. **Audit without printing**: count matches; check journal, syslog, decompressed transcripts, and
   `ps -eo pid,args | grep -i token`; exclude `dsh-subprocess` lines and test fixtures.

## Transferable lessons

| Lesson | Why it generalises |
|---|---|
| The command line is a log line: a supervisor may persist the whole `bash -c` string in a unit description / job record | any agent/CI/runtime that wraps commands can copy `argv` into an external log before the command even runs |
| `argv` is readable while running (`ps`, `/proc/<pid>/cmdline`), and long-lived URL tokens count too | "it's only a local process" is not a boundary on a shared host |
| Compression is not removal: `grep` on `.zstd` finds nothing | audit transcripts with the right decompressor, or you will conclude "clean" while the secret is still there |
| Rotate before scrubbing | logs are copies; revocation is the only control that outlives them |
| Count the leak while excluding your own audit's command lines | otherwise you measure your grep, not the leak |
