# A share you cannot see is a session, not a permission (Windows SMB)

| | |
|---|---|
| **Symptom** | After an agent used `net use ... /user:svc` on the operator's desktop, Explorer on `\\<LAN-IP>\` shows only `svc/` — the operator's own home share `<you>/` and every other share are gone |
| **Tool** | Windows SMB redirector, `net use`, `cmdkey`, `net view` |
| **OS** | Windows 10 / 11 (client), NAS appliance (SMB1-only server) |
| **Root cause** | Windows keeps **one authenticated SMB session per server**. A `net use /user:` from any tool becomes that session; Credential Manager is only consulted when no session exists, so the operator's stored credential never applies |
| **Fix** | Delete the remembered/lingering connections to that one server (`net use \\host\share /delete`), then reopen. Do not touch NAS ACLs |
| **Verify** | `net view \\<LAN-IP>` shows `<you>  Home Directory` (not `svc`), and `dir \\<LAN-IP>\<you>` lists files while `dir \\<LAN-IP>\svc` is access-denied |

## What made it look like a permission problem

The NAS is an old appliance that maps one home share per account. When the active session
belonged to the service account, the server faithfully presented *that* account's view:
one home share named `svc`, none of the operator's shares. Nothing was broken on the server;
the client was simply logged in as somebody else.

## The two commands that separate the layers

```powershell
net use              # remembered connections per server (this is the session identity)
cmdkey /list         # stored credentials (this is what Windows *would* use if no session)
net view \\<LAN-IP>  # shows whose "Home Directory" it is -> tells you the effective identity
```

`cmdkey` already held the operator's credential and still the wrong view was shown, which is
the tell: a live session outranks the credential store.

## Fix (targeted, no reboot)

```powershell
net use \\<LAN-IP>\_BACKUP /delete /y
net use \\<LAN-IP>\<you>   /delete /y
net use \\<LAN-IP>\IPC$    /delete /y
net view \\<LAN-IP>
```

Deleting only the shares for that host leaves other servers' mappings alone.

## Reusable rule

Run service-account SMB tests from the Linux host that owns the credential file, never from
the operator's desktop — one `net use /user:` there silently changes what the human sees in
Explorer for the rest of the day.
