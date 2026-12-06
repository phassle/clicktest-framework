# Windows licence in Azure for test machines

Research for issue 5, serving issue 2 ("Slice 2: the same click test green on the Azure
machine, from a Mac"). This is a recommendation built from Microsoft's own documentation,
not legal advice. Each company must confirm its own position with its own licensing
contact before relying on it.

Out of scope, per the ticket: Windows in a container, and multiple user sessions on one
server (session-host / RDS-style scenarios).

## The question

`infra/azure/create-vm.sh` creates a Windows 11 Enterprise **Target** with
`--license-type Windows_Client`. Which Windows image should a **Target** use, and which
licence does it need? What does `Windows_Client` attest, and when must it change?

## Short answer

- `--license-type Windows_Client` is an attestation, not a licence by itself. It tells
  Azure that the subscription already holds one of a specific list of per-user Microsoft
  licences. If the company holds one of those, Windows 11 Enterprise + `Windows_Client`
  is correct and needs no change. If it does not, this flag must not be used.
- The Visual Studio dev/test benefit is documented as covering only "development and
  testing," and its own terms require everyone touching the subscription to be an active
  Visual Studio subscriber — a condition Microsoft does not say how to apply to an
  unattended, agent-driven test machine or a CI runner. **This is the one open question
  in this ticket that primary sources do not resolve; treat it as unverified.**
- Windows Server 2022/2025 needs no client licence at all: the Windows Server OS cost is
  already included in the normal Azure compute price. It can run desktop apps and UI
  Automation, but only when installed with the **Desktop Experience** option, and
  Microsoft does not document that its UI Automation behaviour is identical to Windows
  11's — that must be verified empirically with the repo's own **Readiness check**
  against the apps under test.
- **Recommendation**: if the company already holds a qualifying per-user licence
  (Microsoft 365 E3/E5, Windows Enterprise E3/E5, or Windows VDA E3/E5) for the people who
  own the Azure subscription, keep Windows 11 Enterprise with `Windows_Client` as today.
  If it does not, do not use the Visual Studio dev/test benefit for an unattended CI
  machine without first confirming with Microsoft/the licensing contact that automated,
  non-human access qualifies; the safer default without a confirmed per-user licence is
  Windows Server 2022/2025 with Desktop Experience, validated against the real apps
  before relying on it.

## Verified facts

### What `Windows_Client` attests

The Azure CLI's own reference for `az vm create` documents `--license-type` directly:

> Specifies that the Windows image or disk was licensed on-premises. To enable Azure
> Hybrid Benefit for Windows Server, use 'Windows_Server'. To enable Multi-tenant Hosting
> Rights for Windows 10, use 'Windows_Client'.
— [`az vm create` reference, Microsoft Learn](https://learn.microsoft.com/en-us/cli/azure/vm?view=azure-cli-latest#az-vm-create)

So the flag is an attestation of **Multitenant Hosting Rights (MTHR)**, the licensing
mechanism that lets a per-user Windows client licence be used on a shared/hosted
server such as an Azure VM, rather than a licence Azure sells or grants itself.

Microsoft's deployment guide for Windows 11 on Azure spells out which licences qualify,
in its "License entitlement" table, and states the requirement for production use in
plain terms:

> For customers with Windows 11 Enterprise E3/E5 per user or Azure Virtual Desktop Access
> per user (User Subscription Licenses or Add-on User Subscription Licenses), Multitenant
> Hosting Rights for Windows 11 allows you to bring your Windows 11 Licenses to the cloud
> and run Windows 11 Virtual Machines on Azure without paying for another license.
>
> ...
>
> Users **must** have one of the below subscription licenses in order to use Windows 11
> images in Azure for any production workload.
>
> **License entitlement:**
> Microsoft 365 E3, E5, A3, A5, F3, Business Premium, Student Use Benefit · Windows
> Enterprise E3, E5 · Windows VDA E3, E5 · Windows Education A3, A5
— [How to deploy Windows 11 on Azure, Microsoft Learn](https://learn.microsoft.com/en-us/azure/virtual-machines/windows/windows-desktop-multitenant-hosting-deployment)

The same page shows the exact mechanics the script already follows — `Windows_Client` as
the ARM template `licenseType` property, or as `-LicenseType` on `New-AzVM` — confirming
`create-vm.sh`'s use of `az vm create --license-type Windows_Client` is the documented,
correct way to set this attestation via the CLI.

Microsoft's separate Windows 11 licensing guidance for virtual desktops adds the
per-user vs. per-device distinction that matters for an automated **Target**: only
**user** subscription licences count here, not device licences.

> Per-device licenses aren't eligible for Azure Virtual Desktop... Windows VDA E3/E5 users
> may access VMs on a Listed Provider's servers dedicated to the specific customer's use.
— [Windows 11 Licensing for Virtual Desktops, Microsoft](https://www.microsoft.com/licensing/guidance/Windows-11-Licensing-for-Virtual-Desktops)
(fetched via web search summary; the source PDF linked from that page is the
["Windows 11/10 licensing brief for Virtual Desktops"](https://download.microsoft.com/download/3/D/4/3D42BDC2-6725-4B29-B75A-A5B04179958B/Licensing_brief_PLT_Windows_10_licensing_for_Virtual_Desktops.pdf))

**What this means for `create-vm.sh`:** `Windows_Client` must only be set when the
Azure subscription's owning organization already holds one of the licences in that list,
assigned on a per-user basis to a real person (e.g. whoever administers or is
accountable for the subscription) — not a per-device licence, and not merely "we have
some Microsoft 365 licenses somewhere." If that licence is not held, the flag is an
incorrect attestation and must be changed, either to the dev/test path below or to
Windows Server.

### The Visual Studio dev/test benefit

Microsoft's own page for client images in Azure draws the production/dev-test line
explicitly:

> You can use Windows 10 Enterprise (x64) or Windows 11 Enterprise (x64) in Azure for
> dev/test scenarios provided you have an appropriate Visual Studio (formerly MSDN)
> subscription.
>
> To run Windows 10 or 11 in a production environment see [How to deploy Windows 10 or 11
> on Azure with Multitenant Hosting Rights].
>
> Active Visual Studio subscribers (people who have acquired a Visual Studio subscription
> license) can use Windows client images for development and testing purposes.
— [Use Windows client images in Azure, Microsoft Learn](https://learn.microsoft.com/en-us/azure/virtual-machines/windows/client-images)

The Pay-As-You-Go Dev/Test offer (the plan this page points to, offer `0023P`) carries its
own usage and audience restrictions:

> This offer is exclusively for active Visual Studio subscribers... your dev/test
> discounted rates continue as long as you maintain your Visual Studio subscription...
> Azure Dev/Test pricing is not available with monthly (cloud) subscriptions... all others
> interacting with resources within the Azure subscription you create based on this offer
> must be active Visual Studio subscribers.
— [Pay-As-You-Go Dev/Test, Azure pricing](https://azure.microsoft.com/en-us/pricing/offers/ms-azr-0023p/)

**Unverified — flagged, not guessed:** neither page defines "development and testing,"
and neither says anything about automated or unattended access, CI runners, or AI
agents. The requirement that "all others interacting with resources" be active Visual
Studio subscribers is written for human subscribers; Microsoft's public documentation
does not state whether an agent-driven **Target** (a machine a coding agent drives
unattended, with no subscriber logging in to use it as a workstation) satisfies that
condition, or whether a CI runner invoking the **Run command** against it would. This is
exactly the ambiguity the ticket anticipated, and it is not resolved by any primary
source found. **Confirm this specific point with Microsoft or the company's own
licensing/Visual Studio administrator before relying on the dev/test benefit for an
unattended, agent-driven test machine.**

### Windows Server 2022/2025 needs no client licence

Azure Hybrid Benefit documentation confirms that a standard (non-benefit) Windows Server
VM in Azure already has its OS licence bundled into the price — Hybrid Benefit is a
*discount* for customers who already separately own Software-Assurance-covered Windows
Server licences, not a requirement to run Windows Server at all:

> The license for Windows Server is covered by Azure Hybrid Benefit, so you only need to
> pay for the base compute rate of the VM. The base compute rate is equal to the Linux
> rate for VMs.
— [Azure Hybrid Benefit for Windows Server, Microsoft Learn](https://learn.microsoft.com/en-us/windows-server/get-started/azure-hybrid-benefit)

Read together with the CLI reference above (`Windows_Server` is only for *Hybrid
Benefit*, a cost optimization — not an eligibility gate), this confirms: an Azure Windows
Server VM created with no `--license-type` (or `--license-type Windows_Server` only if
the company separately owns on-prem Server licences with Software Assurance) needs no
per-user client entitlement of any kind. This is the one option of the three that carries
no licensing conditions to confirm.

Desktop apps and UI Automation-driven click tests need the **Desktop Experience**
installation option, not Server Core:

> Server Core doesn't have a traditional desktop interface... Server Core does not
> include the following GUI shell packages... Server Core doesn't have any accessibility
> tools.
— [What is the Server Core installation option in Windows Server?, Microsoft Learn](https://learn.microsoft.com/en-us/windows-server/administration/server-core/what-is-server-core)

So "Windows Server" for this purpose specifically means a Server 2022/2025 image
installed **with Desktop Experience** (the Azure Marketplace offers both options; the
Desktop Experience SKUs are the ones to use), not Server Core.

**Unverified — flagged, not guessed:** whether UI Automation and desktop apps behave the
same on Server 2022/2025 with Desktop Experience as on Windows 11 is not confirmed by an
official, current Microsoft source. Microsoft's own UI Automation reference page lists
runtime support only up to older server releases:

> UI Automation is supported on the following operating systems: Windows XP, Windows
> Server 2003, Windows Server 2003 R2, Windows Vista, Windows 7, Windows 10, Windows
> Server 2008, Windows Server 2008 R2, Windows Server 2012, Windows Server 2012 R2,
> Windows Server 2016, and Windows Server 2019.
— [UI Automation - Win32 apps, Microsoft Learn](https://learn.microsoft.com/en-us/windows/win32/winauto/entry-uiauto-win32)

This list does not include Windows Server 2022 or 2025, and no updated Microsoft page
naming them was found. This reads as a stale, unmaintained list (UI Automation has not
been pulled from later Windows releases, and Windows 10/11 client aren't separately
listed as client/server-split either) rather than a documented exclusion — but it is not
a confirmed inclusion, so it must not be taken as proof of parity. **Run the repo's own
Readiness check and the actual click tests against a Server 2022/2025 Desktop Experience
image before relying on it as a Windows 11 substitute.**

## Recommendation

1. Find out, with the company's own Microsoft licensing contact or admin, whether the
   organization already holds one of the qualifying per-user licences (Microsoft 365
   E3/E5/A3/A5/F3/Business Premium/Student Use Benefit, Windows Enterprise E3/E5, or
   Windows VDA E3/E5) assigned to a real person accountable for the Azure subscription.
   - **If yes:** `create-vm.sh`'s current Windows 11 Enterprise image with
     `--license-type Windows_Client` is correctly attesting Multitenant Hosting Rights
     and needs no change.
   - **If no:** `Windows_Client` must not be used, and the script must switch to one of
     the paths below.
2. Do not reach for the Visual Studio dev/test benefit as a substitute without first
   confirming, in writing, with Microsoft or the company's own Visual Studio
   administrator, that an unattended, agent-driven **Target** and a CI-triggered **Run
   command** count as "development and testing" and satisfy the "all others interacting
   with resources must be active Visual Studio subscribers" condition. Microsoft's public
   terms do not say either way.
3. Absent a confirmed per-user licence, the licence-free default is Windows Server
   2022/2025 with the **Desktop Experience** installation option (no client licence, no
   Hybrid Benefit needed, OS cost already in the standard Azure price). Before adopting
   it, run the project's **Readiness check** and the real **Click tests** against it, since
   Microsoft does not document that UI Automation and desktop-app behaviour match Windows
   11 exactly.

## Sources

- [`az vm create` reference — `--license-type`](https://learn.microsoft.com/en-us/cli/azure/vm?view=azure-cli-latest#az-vm-create)
- [How to deploy Windows 11 on Azure (Multitenant Hosting Rights, license entitlement table)](https://learn.microsoft.com/en-us/azure/virtual-machines/windows/windows-desktop-multitenant-hosting-deployment)
- [Windows 11 Licensing for Virtual Desktops](https://www.microsoft.com/licensing/guidance/Windows-11-Licensing-for-Virtual-Desktops)
- [Windows 11/10 licensing brief for Virtual Desktops (PDF)](https://download.microsoft.com/download/3/D/4/3D42BDC2-6725-4B29-B75A-A5B04179958B/Licensing_brief_PLT_Windows_10_licensing_for_Virtual_Desktops.pdf)
- [Use Windows client images in Azure (dev/test scenarios)](https://learn.microsoft.com/en-us/azure/virtual-machines/windows/client-images)
- [Pay-As-You-Go Dev/Test offer terms (0023P)](https://azure.microsoft.com/en-us/pricing/offers/ms-azr-0023p/)
- [Azure Hybrid Benefit for Windows Server](https://learn.microsoft.com/en-us/windows-server/get-started/azure-hybrid-benefit)
- [What is the Server Core installation option in Windows Server?](https://learn.microsoft.com/en-us/windows-server/administration/server-core/what-is-server-core)
- [UI Automation - Win32 apps (runtime requirements)](https://learn.microsoft.com/en-us/windows/win32/winauto/entry-uiauto-win32)
- `infra/azure/create-vm.sh` in this repository (current `IMAGE` and `LICENSE_TYPE` defaults)
