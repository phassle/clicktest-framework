# Azure Target

The whole setup, step by step, from an empty Mac to evidence on a pull request: [`docs/tutorial.md`](../../docs/tutorial.md).

Scripts that create a Windows machine in Azure meeting the **Target** contract
(GLOSSARY.md): a Desktop session, reachable at an SSH address, with .NET and
git installed. The steps only a person can do (the Azure login, the licence
decision, the Tailscale key, running `create-vm.sh` itself) are in
[the tutorial, Part 3](../../docs/tutorial.md#part-3-way-b-a-target-in-azure).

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
[the tutorial, 3.3](../../docs/tutorial.md#33-azure-login-and-the-windows-licence), and `docs/research/windows-licence.md`) to get Windows 11 Enterprise instead.

The script is idempotent at the resource-group level: delete the resource
group (below) and run it again for a clean Target, with no manual steps.

## Check it is ready

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

This is the Readiness check (read-only): it reports the screen resolution
and whether the Desktop session, .NET and git are in place. See
[docs/run-command.md](../../docs/run-command.md) and `GLOSSARY.md` ("Readiness check").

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
(default 22:00 UTC, [ADR 0017](../../docs/adr/0017-the-target-shuts-down-at-22-utc.md)) if you forget. Starting it again with `az vm start`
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
| `setup-agent.sh`, `setup-agent.ps1` | Makes the Target a machine the coding agent works on: gh, Node.js, Claude Code, Git Bash on PATH, an SSH key for `agent@localhost`, `CLICKTEST_TARGET`, and the clones under `C:\Source`. Idempotent. See "Agent on the Target". |
| `set-resolution.sh` | `set-resolution.sh agent@host [width] [height]`: sets the Desktop session's screen size (default 1280x1024). It sends the Run command's engine, which makes the change from inside the session. The size survives a reboot. |
| `run-on-target.sh` | Runs a PowerShell script file on the Target over SSH, sent as `-EncodedCommand`. |
| `lib/reject-open-ssh-source.sh` | The check that refuses an SSH source meaning the whole internet; unit-tested in `tests/azure/`. |

## Agent on the Target

To run the coding agent (Claude Code) on the Target itself, writing and testing code on one machine with the same flow as from a Mac ([ADR 0013](../../docs/adr/0013-agent-on-the-target-over-ssh.md), issue #67):

```sh
infra/azure/setup-agent.sh agent@vm-appqapoc-01   # 1. install the tools, the localhost SSH key, CLICKTEST_TARGET
ssh agent@vm-appqapoc-01                          # 2. log in, as a person (open both links on the Mac)
  gh auth login                                   #    GitHub.com, HTTPS, login with a web browser
  claude                                          #    /login, wait for "Login successful", then /exit
infra/azure/setup-agent.sh agent@vm-appqapoc-01   # 3. clone the repos to C:\Source\<owner>\<repo>, check all
```

Step 3 ends with `Ready.` when both logins work. Then work in an SSH session on the Target (plain `ssh` or a Herdr pane):

```sh
cd /c/Source/phassle/clicktest-framework
./clicktest run          # CLICKTEST_TARGET=ssh://agent@localhost is already set
```

`docs/agent-setup.html` draws both setups side by side (the agent on the Mac, and the agent on the Target) and lists the steps for each; open it in a browser.

Run it again after recreating the VM: every step checks first. Its install steps were proven by hand on 2026-12-06, and the script itself was run against the already set-up VM. The first run of the script on a fresh VM is still to be seen. Why each step is needed, and the traps found doing it, are in `learnings/2026-12-06-agent-on-the-target.md`.

## Leaving the machine with Remote Desktop

If you connect with Remote Desktop, closing the window (rather than signing
out) leaves the session merely disconnected, which locks it and can break a
Click test.

**To leave safely:** use the "Disconnect to console" shortcut on the
desktop (from `bootstrap.ps1`) before closing the Remote Desktop window. It
runs the documented command, `tscon <sessionID> /dest:console` (see
`docs/research/desktop-session-over-ssh.md`), which reconnects your session onto the
physical console and disconnects Remote Desktop cleanly, instead of leaving
the session locked.

**If you forget, or the session is disconnected some other way:**

```sh
./clicktest restore --target ssh://agent@vm-appqapoc-01
```

This runs the Readiness check. A ready Target is left alone. Otherwise it
reboots the Target and waits until the Readiness check passes again (about
a minute on `vm-appqapoc-01`); auto-logon gives it a fresh Desktop session.
It exits 0 when the Target is ready, and 3 if it is still not ready after
`--wait` minutes (10 by default). While another run holds the Target's lock
it refuses with exit 6, unless `--force`. See
[docs/run-command.md](../../docs/run-command.md).
