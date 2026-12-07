# Write-up — the operator's shares disappeared after an automated backup test

**Date:** 2026-12-07
**Environment:** Windows 10/11 workstation · NAS appliance on the LAN · an agent session doing
backup work over SSH to a Linux host, with two temporary SMB checks from the desktop

---

## 1. What the operator reported

> "Network drive login as `<you>` no longer shows my `<you>/` folder — under `\\<LAN-IP>\`
> I only see `svc/`."

That reads like a share-permission change on the NAS: one home share visible, the rest gone.
It was not. Nothing on the NAS had changed.

## 2. The first observation that did not fit "permission"

If ACLs had changed, the shares that are *not* per-user (`_SOFTWARE`, `PUBLIC`, `WWW`, …)
would still be listed for everyone. They were not listed either — the listing itself was
scoped to a single account's world. A server-side permission edit does not hide shares from
the share enumeration; an authentication identity does.

## 3. Evidence

### 3.1 Remembered connections (the session left behind)

```
> net use

Status        Local   Remote                          Network
--------------------------------------------------------------------
Disconnected          \\<LAN-IP>\_BACKUP             Microsoft Windows Network
Disconnected          \\<LAN-IP>\<you>               Microsoft Windows Network
Disconnected          \\<LAN-IP>\IPC$                Microsoft Windows Network
OK                    \\<LAN-IP-2>\IPC$              Microsoft Windows Network
```

Those three entries were created earlier in the day by an agent test:

```powershell
net use \\<LAN-IP>\_BACKUP /user:svc <redacted>
```

Windows keeps them as *remembered connections*. Explorer and `net view` reuse the session
identity behind them, even though the status column says `Disconnected`.

### 3.2 Stored credential (the identity that *should* have been used)

```
> cmdkey /list
  Target: Domain:target=<LAN-IP>
  Type: Domain Password
  User: <you>
```

So the operator's own credential was present the whole time. That is the key: the credential
store is not consulted while a session for that server exists.

### 3.3 Effective identity

```
> net view \\<LAN-IP>
  ...
  svc      Disk    Home Directory      <- wrong: this is the service account's view
```

and after the cleanup:

```
> net view \\<LAN-IP>
  ...
  <you>    Disk    Home Directory
  DOWNLOAD / MUSIC / PICTURE / PUBLIC / UPLOAD / VIDEO / WWW
```

Two `dir` calls make the same point from the other side:

```
> dir \\<LAN-IP>\<you>
 Volume in drive \\<LAN-IP>\<you> is <you>
 Directory of \\<LAN-IP>\<you>
 ... (3D Print, *.jpg, *.csv ...)          <- accessible

> dir \\<LAN-IP>\svc
 Access is denied.                        <- and correctly so
```

## 4. Root cause

The Windows SMB redirector maintains **one authenticated session per server**, keyed by the
server, not by the share. Any process that runs `net use \\server\share /user:X` establishes
that session for the whole machine. From then on:

- Explorer reuses it (this is what the operator sees),
- `net view` reuses it (this is why the share list looked "wrongly filtered"),
- `cmdkey` entries are ignored while it lives,
- `net use /delete` on a single share does *not* necessarily drop the session identity, but
  deleting the remembered connections for that host and reopening does.

None of this is a NAS problem, and no ACL had to change.

## 5. Fix

```powershell
# remove only this server's remembered connections
net use \\<LAN-IP>\_BACKUP /delete /y
net use \\<LAN-IP>\<you>   /delete /y
net use \\<LAN-IP>\IPC$    /delete /y

# confirm the effective identity flipped back
net view \\<LAN-IP>          # <you>  Home Directory
dir \\<LAN-IP>\<you>         # files visible
```

If Explorer still shows the old view, close/reopen the window (F5) — the connection cache is
per-process for the shell's network namespace, so an already-open window can lag.

An alternative that also works but is heavier: sign out / reboot, or restart the Workstation
service. Both were avoided because they disturb the operator's other mappings.

## 6. What we changed in the automation

The backup automation must not speak SMB as a service account from a human desktop. The
credential lives on the Linux host (`/etc/<service>.cred`, mode 600) and **all** NAS mounts
and syncs happen there. The desktop is only for viewing.

## 7. Generalisation

> A share you cannot see is a session, not a permission.

Before touching server ACLs, prove *who the client is*: `net use` (sessions),
`cmdkey /list` (stored credentials), `net view \\host` (whose home is presented).
When the stored credential is right and the view is still wrong, the session is the answer.
