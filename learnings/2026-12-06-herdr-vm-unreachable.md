# vm-appqapoc-01 "unreachable" in Herdr (2026-12-06)

Herdr's Spaces panel showed the Target machine `vm-appqapoc-01` as unreachable. It took five separate fixes, found one at a time, to make it connect. The procedure is now the `herdr-reconnect` skill (`~/.claude/skills/herdr-reconnect/`), and starting the VM is the `start-server` skill with `infra/azure/start-vm.sh`.

## What was wrong, in order

1. **The VM was deallocated.** It auto-shuts down at 18:00 UTC. The first start happened shortly before 18:00 UTC (Tailscale last saw it around 18:02), so it was off again minutes later, which looked like a Herdr problem but was not. Lesson: check the power state first, and remember the shutdown time when starting late in the day.
2. **Stale SSH host key for the full Tailscale name.** Herdr connects to `vm-appqapoc-01.<tailnet>.ts.net`; plain `ssh agent@vm-appqapoc-01` worked because the short name had the right key in `known_hosts`, while the full name still had the key of an earlier VM with the same name. Verified the new key through `az vm run-command` (the VM's own `ssh_host_*_key.pub`) before replacing it. Backup: `~/.ssh/known_hosts.bak-2026-12-06`.
3. **hc (herdr-core) was not installed on the VM.** Fixed with `herdr-core machine update vm-appqapoc-01`.
4. **hc refused to start elevated over SSH.** `agent` is an administrator with an autologon desktop session (needed for Click tests), so an SSH session is elevated and hc will not start a core there. Fixed with the scheduled task `HerdrCoreServer` on the VM: `hc server start`, unelevated (`RunLevel Limited`), interactive, at each logon of `agent`.
5. **The saved machine pointed at an old core identity.** Fixed with `herdr-core machine rm` + `machine add agent@vm-appqapoc-01.<tailnet>.ts.net --name vm-appqapoc-01`.

## Dead ends (do not repeat)

- **The `herdr` CLI is not what the Spaces panel uses.** The app runs `herdr-core` (`~/.local/bin/herdr-core`), which has its own machine list. `herdr machine status/reconnect` reported "matching Herdr is not ready", which was misleading: `herdr machine reconnect` never installs anything, and `herdr --remote agent@vm-appqapoc-01` runs `/bin/sh -s` on the remote and fails on Windows/PowerShell.
- **Updating Herdr locally** (`herdr update`, 0.9.3 → 0.9.5) was not needed.

## Why the task is not in `infra/azure/bootstrap.ps1`

Herdr is a personal tool, not part of the repo's setup, and hc is not on the VM when bootstrap runs (Herdr installs it later). The task survives the nightly deallocation, since it is on the VM's disk; it is needed again only if the VM is recreated.
