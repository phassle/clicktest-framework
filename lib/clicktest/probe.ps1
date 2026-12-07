# Gathers the facts for the Readiness check on the Target and prints the
# report. Windows-only. check.sh sends it after judge.ps1, which defines
# Get-ReadinessVerdict and Format-ReadinessReport. Exits 0 when ready, else 1.
$ErrorActionPreference = 'Stop'

function Get-DesktopSessionState {
    # quser lists every session, console and Remote Desktop alike. Any Active
    # session counts.
    try {
        $sessions = quser 2>$null
    } catch {
        return 'Unknown'
    }
    if (-not $sessions) { return 'Disconnected' }
    # Skip the header row. The STATE column holds "Active" or "Disc".
    $dataRows = $sessions | Select-Object -Skip 1
    foreach ($row in $dataRows) {
        if ($row -match '\bActive\b') { return 'Active' }
    }
    return 'Disconnected'
}

function Get-ScreenResolution {
    # CIM needs no desktop handle, unlike System.Windows.Forms.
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
