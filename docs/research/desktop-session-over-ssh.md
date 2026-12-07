# Starting a process in the desktop session over SSH, and recovering from a disconnected RDP session

Research for issue [#22](https://github.com/phassle/clicktest-framework/issues/22), one ticket on the wayfinder map
[Map: decisions for the click test demo](https://github.com/phassle/clicktest-framework/issues/19). Serves
[Slice 2](https://github.com/phassle/clicktest-framework/issues/2): the same **Click test** green on the Azure **Target**,
from a Mac.

All claims below are sourced to a URL. "Verified" means the claim is quoted or closely paraphrased from a
primary source (an official Microsoft Learn/Sysinternals page, or a Win32 API reference). "Unverified /
inference" means the research could not find a primary source that states the claim directly, and it is
instead reasoned from verified facts, or taken from secondary/community sources, as noted.

## TL;DR

- Use a **scheduled task with the `InteractiveToken` logon type** (`schtasks /create ... /it`, i.e. the GUI's
  "Run only when user is logged on") to start a process in the auto-logon desktop session from an SSH
  command. It needs no extra tooling, but exit code and output retrieval are clumsy. **PsExec -i** is easier
  to get exit codes/output back from, but needs the Sysinternals tool deployed and commonly triggers
  antivirus alerts. A **small in-session agent** (started at logon, listening for commands) is the most
  capable but the most work to build and keep running.
- A plain auto-logon desktop **does render** without anyone ever connecting over RDP — Microsoft's own Azure
  VM boot-diagnostics screenshot, which is captured by the hypervisor independently of RDP, is the primary
  evidence for this.
- Disconnecting an RDP session into that same auto-logon session **locks the computer and can break UI
  tests**, per Microsoft's own Azure Pipelines documentation. The documented fix is `tscon <sessionID>
  /dest:console`, which reconnects the user's session to the physical console and disconnects the RDP
  session, rather than leaving it locked.
- Screen resolution on a headless VM defaults to a low value, and Microsoft's own docs say **the Marketplace
  screen-resolution fix task does not work on Azure VMs** — this is an explicitly documented limitation, not
  just forum lore.

## 1. Starting a process in the desktop session from a command that arrives over SSH

### Why this is hard at all

OpenSSH's server component, `sshd`, is installed and run as an ordinary **Windows service** — Microsoft's own
quickstart has you enable it with `Start-Service sshd` / `Set-Service -Name sshd -StartupType 'Automatic'`, or
via the Services MMC snap-in, exactly like any other service
([Get started with OpenSSH Server for Windows](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_install_firstuse)).

Since Windows Vista / Server 2008, all services run in **Session 0**, which the OS keeps non-interactive and
isolated from the sessions where logged-on users run their applications, specifically so that services are
"protected from attacks that originate in application code"
([Impact of Session 0 Isolation on Services and Drivers in Windows](https://learn.microsoft.com/en-us/previous-versions/windows/hardware/design/dn653293(v=vs.85))).
A command that a plain SSH session runs therefore starts as a child of the Session-0 `sshd` service, in a
non-interactive window station, with no path to the auto-logon user's visible desktop — by design, not as a
bug. (The two facts above are each individually verified from primary sources; that they combine to explain
*why* a naive `ssh target "myapp.exe"` can't show a window is this report's inference from them, not a single
quoted sentence.)

The three candidates below are three different ways to cross that Session-0 → interactive-session boundary.

### A. A Scheduled Task with "Run only when user is logged on"

This is the GUI's **"Run only when user is logged on"** option, which the schtasks.exe command line sets with
the `/it` ("interactive-only") flag:

> `/it` — Specifies to run the scheduled task only when the run as user (the user account under which the
> task runs) is logged on to the computer.
([schtasks create](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/schtasks-create))

The Task Scheduler schema confirms what that means for where the task executes:

> **InteractiveToken**: User must already be logged on. The task will be run only in an existing interactive
> session.
([LogonType (principalType) Element](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskschedulerschema-logontype-principaltype-element))

The same `schtasks create` page shows the verbose-query output distinguishing this from a background task:
for a task created with `/it`, "the **Logon Mode** field has a value of **Interactive only**"; for a task run
under `/ru System`, "the **Logon Mode** field has a value of **Background only**", and a note states "The
System account doesn't have interactive logon rights. Users can't see or interact with programs or tasks run
with system permissions" (same source). So the practical recipe is: pre-create the task once (`schtasks
/create /tn ... /tr <path-to-exe> /sc onlogon /ru <autologon-user> /it`, or an XML import with `LogonType`
`InteractiveToken`), then over SSH just trigger it with `schtasks /run /tn <name>`.

- **Needs installed**: nothing beyond stock Windows — `schtasks.exe` is built in. The task itself must be
  pre-registered (one-time setup) under the auto-logon account.
- **Exit code / output**: Task Scheduler does not stream stdout/stderr back to the caller. `schtasks /query
  /v` exposes a **Last Result** field for the task's most recent run (seen, e.g., in the worked example on the
  same `schtasks create` page: `Last Result: 0`), but Microsoft's reference pages for `schtasks query`
  and `schtasks create` document the field's *name*, not a guarantee of exactly when it updates relative to a
  `schtasks /run` call, nor that it is the literal process exit code as opposed to a scheduler status code —
  treat that semantic detail as **unverified**. In practice the caller must have the task's own command
  redirect its stdout/stderr to a file (e.g. `cmd /c myapp.exe > out.log 2>&1`) and then poll/read that file
  and `schtasks /query` over the same SSH connection, rather than getting a live pipe.
- **Known limits**: the user must actually be logged on (auto-logon makes this true at boot, but a logoff
  breaks it until next logon); only one command per task definition (a batch/`cmd /c` wrapper is needed to
  run more than one program per invocation, per the "To schedule a task that runs more than one program"
  example on the same create-task page); there is no live interactive stdin.

### B. PsExec -i

PsExec is a Sysinternals tool, now distributed and documented directly by Microsoft:

> **-i** — Run the program so that it interacts with the desktop of the specified session on the remote
> system. If no session is specified the process runs in the console session. This flag is **required** when
> attempting to run console applications interactively (with redirected standard IO).
([PsExec - Sysinternals](https://learn.microsoft.com/en-us/sysinternals/downloads/psexec))

Run locally on the Target over the SSH shell (no need for PsExec's own `\\computer` remoting, since SSH
already gives a shell there), e.g. `psexec -i 1 -d notepad.exe`, or `psexec -i cmd /c myapp.exe` to capture
output. The same page's examples include running a program "interactively" and capturing the resulting
output locally, e.g. `psexec -i \\marklap ipconfig /all`.

- **Needs installed**: the PsExec binary (part of the PsTools download) placed on the Target; PsExec installs
  a short-lived Windows service (`PSEXESVC`) to relay the call, so it also needs local admin rights to install
  a service, even when targeting the local machine.
- **Exit code / output**: per the same doc, "Error codes returned by PsExec are specific to the applications
  you execute, not PsExec" — i.e. PsExec's own process exit code **is** the launched application's exit code,
  and redirected console I/O (stdin/stdout/stderr) is relayed back through the calling PsExec process, which
  is why `psexec -i \\marklap ipconfig /all` can "display the resulting output locally" per the same doc. This
  is the most complete exit-code/output story of the three options.
- **Known limits**: Microsoft's own publish note on the same page: "some anti-virus scanners report that one
  or more of the [PsTools] are infected with a 'remote admin' virus. None of the PsTools contain viruses, but
  they have been used by viruses, which is why they trigger virus notifications" — expect AV/EDR friction.
  GUI apps injected into a session still need that session to be unlocked to actually show on screen (not
  separately documented on this page, but follows from the "interacts with the desktop of the specified
  session" wording plus the RDP-disconnect-locks-the-computer behavior described in section 3 below).

### C. A small agent process already running inside the session

A custom helper that is started once inside the auto-logon user's session (e.g. via a Startup-folder shortcut
or a `/sc onlogon /it` scheduled task as in option A) and then listens on a local channel (named pipe, loopback
TCP, a watched folder, etc.) for commands arriving indirectly from the SSH connection. Because this agent
already *runs in* the target session, it can simply call the ordinary Win32 `CreateProcess` to launch the
click-test process as a normal child, inheriting its own interactive desktop — no cross-session API needed for
that half.

If instead the dispatching code itself must live in Session 0 (e.g. a Windows service woken by the SSH
command) and needs to reach into the user's session itself, the documented mechanism is:

1. Get the session's user token with `WTSQueryUserToken`, whose own reference page requires "the caller to
   hold the **SE_TCB_NAME** privilege" (i.e. "Act as part of the operating system"), typically only available
   to processes running as `LocalSystem`
   ([WTSQueryUserToken function](https://learn.microsoft.com/en-us/windows/win32/api/wtsapi32/nf-wtsapi32-wtsqueryusertoken)).
2. Pass that token to `CreateProcessAsUser`, whose reference page states: "By default, **CreateProcessAsUser**
   creates the new process on a noninteractive window station with a desktop that is not visible and cannot
   receive user input. To enable user interaction with the new process, you must specify the name of the
   default interactive window station and desktop, `winsta0\default`, in the **lpDesktop** member of the
   **STARTUPINFO** structure", and under Terminal Services, "The process is run in the session specified in
   the token"
   ([CreateProcessAsUserW function](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessasuserw)).

- **Needs installed**: custom code that you write, build and keep running (a small Windows service plus an
  in-session companion, or just the in-session companion if it's triggered via a logon scheduled task as in
  option A). No third-party tool, but ongoing maintenance burden.
- **Exit code / output**: entirely up to the agent's own protocol — it can return the launched process's real
  exit code and full stdout/stderr over whatever channel it uses, with no polling needed. This is the only
  option that can be made to feel like a live pipe.
- **Known limits**: most engineering effort of the three; the `CreateProcessAsUser` reference page also notes
  it "does not load the specified user's profile into the HKEY_USERS registry key" (so `HKEY_CURRENT_USER`
  needs `LoadUserProfile` first if the launched app depends on it), and a Microsoft Q&A thread (secondary,
  **unverified** as official guidance) reports `CreateProcessAsUser` can fail with error 233 if attempted while
  the logon screen is still showing, suggesting a retry loop is needed right after boot.

## 2. Does the desktop render after a plain auto-logon, when nobody has ever connected with RDP?

**Verified: yes.** Azure's own **Boot diagnostics** feature captures a screenshot "from the hypervisor" for
both Windows and Linux VMs, independent of any RDP/SSH connection
([Boot diagnostics for VMs in Azure](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-machines/windows/boot-diagnostics)).
That page's own troubleshooting section for a *stale* screenshot says the first thing to check is a guest-OS
power setting, not RDP:

> If you notice the Boot Diagnostics screenshot for your Azure VM is stale in the Azure portal, first make
> sure the virtual display timeout is disabled in the guest operating system... For Windows, run the
> following command from elevated CMD: `powercfg /setacvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOIDLE 0`...
> For Windows VMs, the Azure provisioning agent... runs the above command during provisioning for VMs created
> from a generalized image.
(same source)

In other words: on a standard Marketplace Windows image, Azure's own provisioning agent already disables the
guest's video-idle timeout, so the console session (where auto-logon puts the user) keeps rendering and Azure
can keep capturing fresh screenshots of it, with no RDP connection ever having been made. The same page notes
an exception worth knowing about: "it's possible to have a particularly old Azure VM created from generalized
image that might not have it set" and that a VM built from "a specialized VHD" needs the `powercfg` command
run manually, because the provisioning agent doesn't run in that case.

## 3. What happens to rendering after an RDP connect and disconnect, and what restores it

**Verified**, directly from Microsoft's own Azure Pipelines documentation for configuring self-hosted Windows
agents to run visible-UI tests with auto-logon — exactly this project's scenario:

> If you use Remote Desktop to access the computer on which an agent is running with autologon, simply
> disconnecting the Remote Desktop causes the computer to be locked and any UI tests that run on this agent
> could fail. To avoid failure, use the `tscon` command on the remote computer to disconnect from Remote
> Desktop. For example: `%windir%\System32\tscon.exe 1 /dest:console`
([Configure for UI testing - Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/test/ui-testing-considerations))

So the mechanism is: connecting RDP to the auto-logon session and then merely *disconnecting* the RDP client
(closing the window without signing out) leaves that session **locked**, not rendering/interactable, which
breaks click tests that depend on a visible, unlocked desktop. The documented recovery is **not** a reboot or
"keep an RDP client connected forever" — it's `tscon`, which the command's own reference page describes as
connecting one session to another and disconnecting the session named in `/dest`:

> `/dest:<sessionname>` — Specifies the name of the current session. This session will disconnect when you
> connect to the new session. You can also use this parameter to connect the session of another user to a
> different session.
([tscon](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/tscon))

Run as `tscon <sessionID> /dest:console` (the Azure Pipelines doc's own example uses session ID `1`), this
takes the RDP-owned session and reconnects it onto the physical console, which both restores rendering on
that session and drops the network RDP connection — "preserves the UI session and allows UI tests to run" per
the same Azure Pipelines doc, which also gives a batch-file pattern to auto-discover the current session ID via
`query user %USERNAME%` instead of hard-coding "1". Two caveats straight from the `tscon` reference page: "You
must have Full Control access permission or Connect special access permission to connect to another session"
and "You can't connect to the console session" (the latter refers to naming the console session as the
*source* session ID, not as a `/dest` target name, which is how the Azure Pipelines example uses it).

**Unverified / needs on-machine testing**: whether a reboot alone (without ever running `tscon`) also clears a
locked, disconnected session — no primary source addresses this directly; the documented, Microsoft-endorsed
fix is `tscon`, not a reboot. Likewise "keeping a client connected" is a workaround only in the trivial sense
that if RDP is never disconnected the lock never happens — no source recommends it as a practice, and it
would block the SSH-triggered automation entirely while the RDP window stays open.

## 4. What screen resolution does the session get, and can it be set?

The same current, official Azure Pipelines doc is explicit that the general-purpose fix does **not** apply to
Azure VMs specifically:

> Before running UI tests, you might need to adjust the screen resolution so that apps render correctly. For
> this, a screen resolution utility task is available from Marketplace... The resolution util task also does
> not work for Azure virtual machines.
([Configure for UI testing - Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/test/ui-testing-considerations))

This is a verified, explicit statement from Microsoft that the standard tool for this problem is documented
as **not working** on the Target's own platform (Azure VM). Combined with community reports (Microsoft Q&A
threads, **unverified** as official guidance) that manual registry edits under the `SIMULATED`/`MSBDD`
(Microsoft Basic Display Driver) display keys and Hyper-V's own `Set-VMVideo` cmdlet were tried and did not
change the resolution on Azure-hosted guests, the practical implication is: **do not rely on an in-guest
resolution fix for this Target.** No primary source documents a default numeric value (e.g. "1024×768")
specifically for Azure VM console/RDP sessions; that number appears only in secondary/community sources about
headless VMs in general, so it is **unverified** for this exact Target.

## What stayed unverified

- Exact semantics of the Scheduled Task "Last Result" field (literal process exit code vs. a scheduler status
  code), and the precise timing guarantee between `schtasks /run` and that field updating.
- Whether a plain reboot (without `tscon`) also clears a locked, RDP-disconnected session.
- The exact default screen resolution Azure assigns to a headless VM's console/RDP session, and whether any
  in-guest method (registry or otherwise) reliably changes it — Microsoft's own docs say the standard
  Marketplace-task fix does not work for Azure VMs, but do not document a working alternative for this
  specific platform.
- `CreateProcessAsUser`'s error-233-during-logon-screen behavior and retry need (sourced only to a community
  Microsoft Q&A thread, not an official reference page).
- Whether the GUI "Run only when user is logged on" checkbox and the `/it` schtasks flag are a byte-for-byte
  identical setting in every Windows version — verified that both map to the schema's `InteractiveToken`
  logon type and to the same "Interactive only" logon mode shown by a verbose query, but not verified beyond
  that.

## Sources

- [OpenSSH for Windows overview](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh-overview)
- [Get started with OpenSSH Server for Windows](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_install_firstuse)
- [Impact of Session 0 Isolation on Services and Drivers in Windows](https://learn.microsoft.com/en-us/previous-versions/windows/hardware/design/dn653293(v=vs.85))
- [schtasks create](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/schtasks-create)
- [schtasks query](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/schtasks-query)
- [LogonType (principalType) Element](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskschedulerschema-logontype-principaltype-element)
- [PsExec - Sysinternals](https://learn.microsoft.com/en-us/sysinternals/downloads/psexec)
- [WTSQueryUserToken function](https://learn.microsoft.com/en-us/windows/win32/api/wtsapi32/nf-wtsapi32-wtsqueryusertoken)
- [CreateProcessAsUserW function](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessasuserw)
- [Configure for UI testing - Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/test/ui-testing-considerations)
- [tscon](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/tscon)
- [Boot diagnostics for VMs in Azure](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-machines/windows/boot-diagnostics)
