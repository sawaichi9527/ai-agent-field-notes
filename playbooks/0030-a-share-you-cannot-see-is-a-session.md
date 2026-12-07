# A share you cannot see is a session, not a permission

**When to use:** a Windows client suddenly sees the "wrong" set of shares on a file server —
one home folder instead of the usual ones, or another user's home — while nothing was changed
on the server.

Windows keeps **one authenticated SMB session per server**. Any process can create it, and it
outranks the credential store. A single automated `net use \\host\share /user:service ...`
therefore changes what the *human* sees in Explorer until the session is removed.

## Steps

1. **Read the sessions, not the permissions.**

   ```powershell
   net use                 # remembered/mapped connections per server
   cmdkey /list            # stored credentials (what Windows would use with no session)
   net view \\<host>       # whose "Home Directory" is presented = effective identity
   ```

2. **Compare the two identities.** If `cmdkey` shows the right user but `net view` presents a
   different home share, the session wins — stop looking at ACLs.

3. **Prove it from both sides with `dir`.** The correct home lists files; the other account's
   home returns `Access is denied`. That asymmetry is the signature: authentication, not policy.

4. **Delete the remembered connections for that host only.**

   ```powershell
   net use \\<host>\<share-a> /delete /y
   net use \\<host>\<share-b> /delete /y
   net use \\<host>\IPC$      /delete /y
   net view \\<host>          # now shows your own Home Directory
   ```

   Do not delete `net use * /delete` blindly if the machine has other servers mapped.

5. **Refresh the shell.** An already-open Explorer window can keep the old view; close it or
   press F5. A sign-out is the heavy fallback (`Restart-Service Workstation` needs admin).

6. **Fix the automation, not the server.** If a script needs a service account on a share, run
   it where its credential file lives (the Linux host, a dedicated VM), never from the
   operator's desktop. Keep the credential in a mode-600 file and mount there.

## Why "permission" is the wrong first hypothesis

A real ACL change removes access to *specific shares* but leaves share enumeration intact and
does not relabel your home directory as somebody else's. The label `Home Directory` next to a
foreign account name is proof the server thinks you are that account.

## Checklist

- [ ] `net use` shows entries for the host with the service account
- [ ] `cmdkey /list` has the right user
- [ ] `net view \\host` presents the wrong home share
- [ ] `dir` on your share fails / theirs succeeds (or vice versa)
- [ ] after deleting the host's connections, `net view` presents your own home
- [ ] the automation no longer authenticates from the desktop
