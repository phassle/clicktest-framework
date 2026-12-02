# Gathers the raw facts the Readiness check judges, on the Target itself.
# Windows-only (quser, CIM) and desktop-session-dependent, so this cannot be
# unit-tested on a Mac; see judge.ps1 and tests/clicktest/judge_test.ps1 for
# the part that is. This script is sent to the Target as-is (concatenated
# after judge.ps1, so Get-ReadinessVerdict and Format-ReadinessReport are
# already defined) by lib/clicktest/check.sh's run_probe, and prints only the
# plain-text report on stdout.
#
# NEEDS A TARGET TO VERIFY: every cmdlet below has only been checked by
# reading Microsoft's own reference pages, never run against a real Windows
# machine (see infra/azure/HUMAN-CHECKLIST.md).
$ErrorActionPreference = 'Stop'

function Get-DesktopSessionState {
    # `query user` lists every session on the machine, including whether it
    # is Active or Disc(onnected), for both the console and Remote Desktop.
    # The Spec treats active-on-console and active-over-Remote-Desktop the
    # same, so this reports Active as soon as any session is.
    try {
        $sessions = quser 2>$null
    } catch {
        return 'Unknown'
    }
    if (-not $sessions) { return 'Disconnected' }
    # Skip the header row; a data row's STATE column holds "Active" or "Disc".
    $dataRows = $sessions | Select-Object -Skip 1
    foreach ($row in $dataRows) {
        if ($row -match '\bActive\b') { return 'Active' }
    }
    return 'Disconnected'
}

function Get-ScreenResolution {
    # Read from the video controller over WMI/CIM rather than
    # System.Windows.Forms, so this works even when called from a
    # non-interactive window station (no desktop handle required).
    $controller = Get-CimInstance -ClassName Win32_VideoController | Select-Object -First 1
    [PSCustomObject]@{
        Width  = [int]$controller.CurrentHorizontalResolution
        Height = [int]$controller.CurrentVerticalResolution
    }
}

function Get-InstalledVersion {
    param([Parameter(Mandatory)] [string] $Command, [string[]] $Arguments = @('--version'))
    try {
        $output = & $Command @Arguments 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $output) { return $null }
        return ($output | Select-Object -First 1).ToString().Trim()
    } catch {
        return $null
    }
}

$sessionState = Get-DesktopSessionState
$resolution = Get-ScreenResolution
$dotnetVersion = Get-InstalledVersion -Command 'dotnet' -Arguments @('--version')
$gitVersion = Get-InstalledVersion -Command 'git' -Arguments @('--version')

$verdict = Get-ReadinessVerdict -SessionState $sessionState `
    -ResolutionWidth $resolution.Width -ResolutionHeight $resolution.Height `
    -DotNetVersion $dotnetVersion -GitVersion $gitVersion

Format-ReadinessReport -Verdict $verdict | Write-Output

if ($verdict.Ready) { exit 0 } else { exit 1 }
