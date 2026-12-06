# Azure Target

Scripts that create a Windows machine in Azure meeting the **Target** contract
(GLOSSARY.md): a Desktop session, reachable at an SSH address, with .NET and
git installed. See the Spec (issue #40, "The Target") for the full contract,
and `infra/azure/HUMAN-CHECKLIST.md` for the steps only a person can do
(Azure login, the licence confirmation, the SSH key).

## Create

```sh
az login
export SUBSCRIPTION="<name or id of the subscription>"
TS_AUTHKEY=tskey-auth-... ./create-vm.sh
```

This creates `vm-appqapoc-01` in the `rg-appqapoc` resource group, joined to
your Tailscale network, and prints its address (`ssh://agent@vm-appqapoc-01`)
and a generated admin password. Save the password in a password manager; it
is shown once.

Run it again with `VM_NUMBER=02` (etc.) for a second machine in the same
resource group, or `ACCESS=public-ip ALLOWED_SSH_SOURCE=<your IP>` instead of
Tailscale. See the comment at the top of `create-vm.sh` for every variable.

By default the machine is Windows Server with Desktop Experience, which
needs no Windows client licence. Set `WINDOWS11_LICENSE_CONFIRMED=true` only
after confirming the subscription holds a qualifying per-user licence (see
the checklist and `docs/research/windows-licence.md` on branch
`research/windows-licence`) to get Windows 11 Enterprise instead.

The script is idempotent at the resource-group level: delete the resource
group (below) and run it again for a clean Target, with no manual steps.

## Check it is ready

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

This is the Readiness check (read-only): it reports the screen resolution
and whether the Desktop session, .NET and git are in place. See the root
`clicktest` script and `GLOSSARY.md` ("Readiness check").

## Start and stop

A stopped (deallocated) machine only costs its disk, not compute. To start
it and wait until it answers on SSH, run
`infra/azure/start-vm.sh vm-appqapoc-01` (add `--check` to run the
Readiness check too; `--list` shows every server in `servers.txt` and its
state); it leaves a running machine alone. By hand:

```sh
az vm start      --subscription "$SUBSCRIPTION" -g rg-appqapoc -n vm-appqapoc-01
az vm deallocate --subscription "$SUBSCRIPTION" -g rg-appqapoc -n vm-appqapoc-01
```

The machine also auto-shuts down every evening at `SHUTDOWN_TIME_UTC`
(default 18:00 UTC) if you forget. Starting it again with `az vm start`
restores the same address and the same installed software; nothing needs
re-running.

## Delete

```sh
az group delete --name rg-appqapoc --subscription "$SUBSCRIPTION"
```

This deletes the machine and everything created alongside it (disk, network
interface, public IP, NSG). Running `create-vm.sh` again afterwards gives a
working Target from nothing.

## Files

| File | What it does |
|---|---|
| `create-vm.sh` | Creates the resource group and the machine, then runs `bootstrap.ps1` on it via `az vm run-command`. |
| `start-vm.sh` | Starts a server from `servers.txt` if it is stopped and waits until it answers on SSH; unit-tested in `tests/azure/`. |
| `servers.txt` | The servers `start-vm.sh` knows: name, resource group, SSH user, SSH host. A new server is one more line. |
| `bootstrap.ps1` | Installs OpenSSH, .NET and git, joins Tailscale (if a key is given), turns on auto-logon, turns off screen lock/screen saver/sleep, and restricts Remote Desktop to the same source as SSH. |
| `lib/reject-open-ssh-source.sh` | The check that refuses an SSH source meaning the whole internet; unit-tested in `tests/azure/`. |

## Leaving the machine with Remote Desktop

If you connect with Remote Desktop, closing the window (rather than signing
out) leaves the session merely disconnected, which locks it and can break a
Click test.

**To leave safely:** use the "Disconnect to console" shortcut on the
desktop (from `bootstrap.ps1`) before closing the Remote Desktop window. It
runs the documented command, `tscon <sessionID> /dest:console` (see
`docs/research/desktop-session-over-ssh.md` on branch
`research/desktop-session-over-ssh`), which reconnects your session onto the
physical console and disconnects Remote Desktop cleanly, instead of leaving
the session locked.

**If you forget, or the session is disconnected some other way:**

```sh
./clicktest restore --target ssh://agent@vm-appqapoc-01
```

This moves the Desktop session to the console, re-runs the Readiness check,
and reboots the machine only if the check still fails — see the root
`clicktest` script and `GLOSSARY.md` ("Desktop session"). Confirm it worked
with `./clicktest check --target ssh://agent@vm-appqapoc-01` afterwards.
Whether moving the session to the console over SSH actually works for this
Target is recorded in `docs/adr/0003-run-over-ssh.md` ("Restore command");
`infra/azure/HUMAN-CHECKLIST-44.md` has the exact steps to prove it with a
Remote Desktop client.
