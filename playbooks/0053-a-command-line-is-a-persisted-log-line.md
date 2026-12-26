# Playbook 0053 — A command line is a persisted log line

**Applies to:** any agent that runs shell commands through a logging supervisor (systemd transient
scopes, CI runners, container runtimes, terminal wrappers), and any human who types a secret into
`bash -c`, `curl -H`, `git clone https://user:token@…`, or a URL.
**Answers:** "I passed a token to a command — where is it still stored, and what do I do now?"

This is the method behind
[`cases/2026-12-26-agent-argv-secret-persisted-in-journald/`](../cases/2026-12-26-agent-argv-secret-persisted-in-journald/).

## The rule

**A secret in `argv` is already in a log before the command runs.** The process table is readable, and
many supervisors copy the command string into a persistent record (unit description, job log, audit
event, session transcript). Removing the variable from the process afterwards does not remove those
copies.

## Where a command string goes

| Source | Where it persists | Who can read it |
|---|---|---|
| systemd transient scope unit description (DSH bash tool) | journald (persistent) + rsyslog `/var/log/syslog` | `adm` / `systemd-journal`, root |
| process argv | `/proc/<pid>/cmdline`, `ps` | same user, root (more depending on `hidepid`) |
| interactive shell | `~/.bash_history` | user, root |
| agent session transcript | `~/.dsh/sessions/...` (often compressed `.zstd`) | user, root |
| CI / container runtime | job logs, `docker inspect` / k8s pod spec | job readers, cluster admins |
| auditd | execve audit record | root |

## What to do when a secret was passed in `argv`

1. **Rotate/revoke first.** Every copy becomes worthless; scrubbing is secondary. Do not wait for
   cleanup.
2. **Enumerate the copies**, not just the one you saw:
   - `journalctl` — and remember it is persistent across boots;
   - `/var/log/syslog` (and rotated/compressed syslog files);
   - the agent session transcript (decompress `.zstd` first — `grep` on the compressed file sees
     nothing);
   - running processes' argv;
   - shell history, CI logs, backups/disk images you know about.
3. **Scrub only after rotation** (destructive; take a copy first if policy requires). Journal:
   `journalctl --rotate` + targeted cleanup/removal of old files. Syslog: truncate/rotate. Session
   transcript: delete/replace the session if the secret was pasted into chat.
4. **Audit by count, never by printing values.** Mask outputs. Exclude the agent's own command lines
   (`dsh-subprocess`) from the count — your grep command string is itself logged — and watch for
   synthetic fixtures (a `github_pat_` test string in a package store is not a leak).

## How to pass secrets without `argv`

| Transport | Notes |
|---|---|
| File / FD (mode 600, `/dev/shm` or `$XDG_RUNTIME_DIR`) | best; read by the command, delete afterwards |
| stdin | good for one-shot tools (`curl --data-binary @-`, `--header <(...)` where supported) |
| Header/config file | `curl -H @<file>`, `curl --config <file>` keep the token out of curl's argv |
| Credential helper | git `credential.helper`, `GIT_ASKPASS`, netrc (protect the file) |
| Environment variable | better than argv, not perfect: `/proc/<pid>/environ` is readable by the same user/root |
| Agent-managed secret | inject from a credential store outside the logged command, or have the command open a file |

## Checklist

- [ ] old secret revoked/rotated; new one scoped and short-lived
- [ ] no secret-shaped string in any command string of recent boots
- [ ] journal, syslog (+ rotated), decompressed transcripts, and running argv checked
- [ ] scripts read secrets from a file/stdin/credential helper, not `argv`
- [ ] audit excludes `dsh-subprocess` lines and synthetic fixtures
- [ ] URLs in browser argv checked for `?token=` (long-lived tokens do not belong in URLs)

## Anti-patterns

- ❌ `TOK="…"; curl -H "Authorization: Bearer $TOK"` in a tool command "just for one call"
- ❌ `git clone https://user:TOKEN@host/…` (token in argv, shell history and remote URL)
- ❌ cleaning the journal and calling it done, without rotating
- ❌ concluding "no leak" from `grep` on compressed session files
- ❌ counting matches without excluding the audit's own command lines and test fixtures
