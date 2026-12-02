# Human checklist: finishing ticket #42

Everything that does not need Azure access or a licence decision is done
(see the branch's commits). This is what is left, in order, for a person
with an Azure subscription and a licence contact. Each step names the
acceptance criterion (from issue #42) it proves.

Do not paste a key, password, subscription id or IP address into an issue,
a commit message or a terminal transcript you share. Keep this checklist's
own filled-in values (subscription id, addresses) out of git; note them
somewhere private instead (a password manager, a private doc).

## 0. Prerequisites (not an acceptance criterion by itself)

```sh
az login
export SUBSCRIPTION="<name or id of your Azure subscription>"
```

Expected: `az login` opens a browser and signs you in; `az account show
--subscription "$SUBSCRIPTION"` prints your subscription's name.

## 1. Confirm the Windows licence

Ask whoever administers your organization's Microsoft licensing: does the
organization hold one of Microsoft 365 E3/E5, Windows Enterprise E3/E5 or
Windows VDA E3/E5, assigned per-user to someone accountable for this Azure
subscription? (Not a per-device licence, and not "we have some Microsoft 365
licenses somewhere" — see `docs/research/windows-licence.md` on branch
`research/windows-licence` for exactly what qualifies and why.)

- **If yes:** you may set `WINDOWS11_LICENSE_CONFIRMED=true` in step 4 below,
  to get Windows 11 Enterprise.
- **If no, or unsure:** leave it unset. The default needs no client licence:
  Windows Server with Desktop Experience.

**Expected result:** a clear yes/no answer, recorded privately (not in this
repo). **Proves:** AC1, first half ("the licence is confirmed").

## 2. Check the image exists in your region

```sh
# Windows 11 path (only if step 1 was "yes"):
az vm image list-skus -l swedencentral -p MicrosoftWindowsDesktop -f windows-11 -o table

# Default (Windows Server) path:
az vm image list-skus -l swedencentral -p MicrosoftWindowsServer -f WindowsServer -o table
```

Replace `swedencentral` with your `LOCATION` if you override it. Confirm the
SKU `create-vm.sh` uses is in the list (`win11-24h2-ent` for Windows 11, or
`2022-datacenter-azure-edition` for the Windows Server fallback — the
`create-vm.sh` default). If your region does not have it, pick another SKU
from the list and set `IMAGE` to its full urn when you run `create-vm.sh`.

**Expected result:** the SKU appears in the table, or you have picked a
replacement. **Proves:** AC1, second half ("the image name exists in the
region").

## 3. See the open-internet SSH source get rejected (if you use `public-ip`)

Skip this step if you use the default `ACCESS=tailscale`.

```sh
ACCESS=public-ip ALLOWED_SSH_SOURCE=0.0.0.0/0 ./infra/azure/create-vm.sh
```

**Expected result:** the script exits immediately with "ALLOWED_SSH_SOURCE
must not be the whole internet", before creating anything. Then run it for
real with your own address:

```sh
ACCESS=public-ip ALLOWED_SSH_SOURCE=<your IP address>/32 ./infra/azure/create-vm.sh
```

**Proves:** AC2 ("The create script rejects an SSH source that means the
whole internet").

## 4. Create the machine

```sh
TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
# or, with the licence confirmed in step 1:
WINDOWS11_LICENSE_CONFIRMED=true TS_AUTHKEY=tskey-auth-... ./infra/azure/create-vm.sh
```

This takes several minutes (the VM boot, then installing OpenSSH, .NET, git
and Tailscale, then a restart). Watch the "Output from the installation"
JSON the script prints: `exitCode` should be `0`.

**Expected result:** the script ends with "Done." and an address like
`ssh://agent@vm-appqapoc-01`. Save the printed password in a password
manager.

**Proves:** the first half of AC3 ("the machine has .NET and git installed,
auto-logon on, and screen lock and sleep off") — the rest of AC3 is
confirmed by step 5.

## 5. Run the Readiness check

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 0, output including "Resolution: ..." (at
least `1024x768`) and "Target is ready."

**Proves:** AC3 in full (the session is active, so auto-logon and the
no-lock/no-sleep settings held), and AC4 ("`clicktest check` passes on the
machine. It reports the screen resolution and fails below 1024x768.").

## 6. Break a precondition on purpose

Pick one (over SSH or Remote Desktop). git's install path depends on the
Chocolatey package's choice (typically under `C:\Program Files\Git`); find
it first, then rename it out of the way:

```sh
ssh agent@vm-appqapoc-01 '$p = (Get-Command git).Source; Rename-Item $p "$p.bak"'
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 3, with a clear message naming git as
missing (not a crash, not a silent pass). Undo it afterwards (searches
`C:\Program Files` for the renamed file, so it works regardless of exactly
where it landed):

```sh
ssh agent@vm-appqapoc-01 'Get-ChildItem "C:\Program Files" -Recurse -Filter git.exe.bak -ErrorAction SilentlyContinue | ForEach-Object { Rename-Item $_.FullName ($_.FullName -replace "\.bak$", "") }'
```

**Proves:** AC5, first half ("`clicktest check` fails with a clear message
when one precondition is broken on purpose").

## 7. Check a disconnected Desktop session

Connect with Remote Desktop to the machine's address, then close the Remote
Desktop window without signing out (do not use the "disconnect to console"
desktop shortcut this time — that is the fix, not the break).

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 3, with a message naming the disconnected
Desktop session. Then use the "Disconnect to console" shortcut on the
machine's desktop (reconnect with Remote Desktop, double-click it, then
close Remote Desktop again) and re-run the check to confirm it passes again.

**Proves:** AC5, second half ("... and when the Desktop session is
disconnected").

## 8. Check the missing-Target error

From your own machine, with no Target given at all:

```sh
unset CLICKTEST_TARGET
./clicktest check
```

**Expected result:** exit code 5, with a message naming both `--target` and
`CLICKTEST_TARGET`. (This needs no Azure access; you can also run it right
now, before creating anything.)

**Proves:** AC6 ("With neither `--target` nor `CLICKTEST_TARGET`, the
command stops with an error that names both.").

## 9. Delete and recreate

```sh
az group delete --name rg-appqapoc --subscription "$SUBSCRIPTION"
./infra/azure/create-vm.sh   # same flags as step 4
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** the second `create-vm.sh` run succeeds with no manual
steps beyond re-running it, and the Readiness check passes again on the new
machine.

**Proves:** AC7 ("Deleting the resource group and running the create script
again gives a working Target without manual steps.").

## 10. Review the README

Read `infra/azure/README.md` and confirm it actually describes how to
create, start, stop and delete the machine (it should, as written, but this
is the one step that is just a read, not a run).

**Proves:** AC8 ("A README beside the Azure scripts describes how to create,
start, stop and delete the machine.").

## When you are done

Leave the machine running only if you are about to use it; otherwise
deallocate it (`infra/azure/README.md`, "Start and stop") or delete the
resource group. Do not tick the checkboxes on issue #42 yourself if an
agent is tracking them — report back what passed and what did not instead.
