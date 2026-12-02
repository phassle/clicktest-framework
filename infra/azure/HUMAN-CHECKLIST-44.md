# Human checklist: finishing ticket #44

Everything that does not need a Remote Desktop client is done (see the branch's commits):
`clicktest restore` is built and unit-tested, the "disconnect to console" desktop shortcut
already exists (`infra/azure/bootstrap.ps1`, from ticket #42), and the already-ready,
nothing-touched path was confirmed live against the healthy Target.

What is left needs a person with a Remote Desktop client, because it needs a genuinely
*disconnected* Desktop session, which an agent was told not to produce itself (it would risk
the Target's session while another agent's runs are in progress). This proves the Spec's
acceptance criterion 1 ("After a Remote Desktop connect and disconnect, `clicktest restore`
makes `clicktest check` pass again") and settles the ADR's one open point: whether `tscon`
issued over SSH actually reconnects a disconnected session.

Do not paste a key, password or address into an issue, a commit message or a terminal
transcript you share.

## 1. Confirm the Target is ready before you start

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 0, `Resolution: ...` and `Target is ready.` If it is not
ready for an unrelated reason, fix that first — this checklist assumes a healthy starting
point.

## 2. Disconnect a Remote Desktop session and watch the check fail

Connect to the Target's address with a Remote Desktop client, then close the Remote Desktop
window **without** signing out and **without** using the "Disconnect to console" desktop
shortcut (that shortcut is the fix this ticket is proving, not the break).

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 3, with a message naming the disconnected Desktop session
(wording like "The Desktop session is disconnected (state: Disconnected)").

**Proves:** half of the ADR's pending open point — that a plain RDP disconnect (without the
shortcut) does break the session, which is what `clicktest restore` must then fix.

## 3. Run the restore command

```sh
./clicktest restore --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 0, with output like:

```
Target is not ready:
  - The Desktop session is disconnected (state: Disconnected). Reconnect it, then run 'clicktest check' again.
Moving the Desktop session to the console...
Target is now ready (resolution 1024x768).
```

If instead it prints "Target is still not ready after moving the session to the console"
and exits 3 with "Rebooting the Target...", `tscon` over SSH did **not** work — see "If it
fails" below.

**Proves:** the Spec's acceptance criterion 1 in full, and settles the ADR's main open
point: `tscon` issued over SSH does move a disconnected Remote Desktop session onto the
console.

## 4. Confirm the check now passes again

```sh
./clicktest check --target ssh://agent@vm-appqapoc-01
```

**Expected result:** exit code 0, `Target is ready.` — the same as step 1, with no manual
fix in between besides running `clicktest restore`.

## If it fails: the restore command is the reboot alone

If step 3 reaches the "Rebooting the Target..." branch, the Target will be unreachable for a
short time (it issues `shutdown.exe /r /t 0 /f`). Wait a minute or two, then re-run step 1.
If it comes back ready, the reboot did fix it — note in the ADR
(`docs/adr/0003-run-over-ssh.md`, "Restore command (ticket #44)") that `tscon` over SSH does
not reconnect a disconnected session for this Target, so the restore command's practical
behaviour is "the reboot alone", exactly the Spec's named fallback. No code change is
needed either way: `cmd_restore` already falls through to the reboot whenever the
post-`tscon` recheck still fails.

## 5. Record the result

Fill in the ADR's "Pending live proof" table (`docs/adr/0003-run-over-ssh.md`) with
whichever of the two outcomes above happened, and update
`docs/known-limitations.md`'s matching bullet if the outcome is "the reboot alone" (that is
a limitation worth naming; "`tscon` worked" is not).

## When you are done

Leave the Target in a ready state (re-run `clicktest check` to confirm) before another agent
needs it. Do not tick acceptance criteria on issue #44 yourself if an agent is tracking them
— report back what passed and what did not instead.
