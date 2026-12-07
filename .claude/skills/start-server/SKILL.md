---
name: start-server
description: "Start one of our Azure servers (such as the Target machine vm-appqapoc-01) and wait until it answers on SSH, with infra/azure/start-vm.sh; lists the servers to choose from when none is named, and adds new ones. Use when a server is unreachable or stopped (they auto-shut down in the evening), when an ssh:// Target or the Spaces panel shows a server as unreachable, before running Click tests against one, or when asked to start or add a server."
metadata:
  version: 0.2.0
---

# Start a server

The servers live in `infra/azure/servers.txt`, one per line. They deallocate themselves in the evening (the Target machine at 22:00 UTC). Start them with the script, never by hand with `az`.

## 1. Know which server

If the user named a server (or it is obvious from what is unreachable), go to step 2. Otherwise list them:

```sh
infra/azure/start-vm.sh --list
```

It prints each server's name, current state (`VM running`, `VM deallocated`, `not found`) and SSH address. Ask the user which one to start with AskUserQuestion, one option per server, its state in the description. Recommend the server that is not running if only one is not. Never guess: running the script with no name only prints the list and exits 2.

## 2. Start it

```sh
infra/azure/start-vm.sh <name>            # start if stopped, wait for SSH
infra/azure/start-vm.sh <name> --check    # also run the Readiness check (./clicktest check)
```

It is safe to run at any time: a running server is left alone, one still shutting down is waited for, then started. It ends by printing the address, such as `ssh://agent@vm-appqapoc-01`. Run it with a Bash timeout of 600000 ms.

| Exit | Meaning | Do this |
|---|---|---|
| 0 | Up and answers on SSH (with `--check`: Readiness check passed too) | Carry on. A Spaces panel showing "unreachable" reconnects when it retries. |
| 1 | Not found, `az vm start` failed, or running but SSH never answered | Read the message. "cannot find": set `SUBSCRIPTION` or fix the server's resource group. SSH never answered: check Tailscale on this computer with `tailscale status`. |
| 2 | No server or an unknown one named, or `az` missing or not logged in | No/unknown name: back to step 1. Not logged in: ask the user to run `! az login` (it is interactive), then run the script again. |

## 3. If Herdr's Spaces panel still shows it unreachable

Exit 0 means SSH works, but the Herdr app keeps its own connection. Use the personal `herdr-reconnect` skill: it reads `~/.local/bin/herdr-core machine ls` and maps each reason to its fix (stale host key, hc missing, elevated Windows core, old core identity). If that skill is not installed, background is in `learnings/2026-12-06-herdr-vm-unreachable.md`.

## Add a new server

Add one line to `infra/azure/servers.txt`:

```
<azure-vm-name> <resource-group> <ssh-user> [<ssh-host>]
```

`<ssh-host>` defaults to the VM name, which is its Tailscale name. Then run `infra/azure/start-vm.sh --list`: the new server must show a state, not `not found`. Ask the user for the resource group and SSH user if you cannot find them; `az vm list -d -o table` shows every VM in the subscription and its resource group.

## Settings and stopping

Optional environment variables: `SUBSCRIPTION` (default: the az CLI's current one), `SERVERS_FILE`, `SSH_TRIES`; see `infra/azure/start-vm.sh --help`. To stop a server early, see "Start and stop" in `infra/azure/README.md`, and ask the user first, since that ends any session on it.

Unit tests: `bash tests/azure/start_vm_test.sh` (stub `az` and `ssh`, no Azure needed).
