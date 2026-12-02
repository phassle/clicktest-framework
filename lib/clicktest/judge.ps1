# The Readiness check's judging logic: pure functions over already-captured
# probe facts. They call no cmdlet that only works on Windows or only inside a
# Desktop session, so they run under pwsh anywhere (including on a Mac) and
# are unit-tested there (see tests/clicktest/judge_test.ps1).
#
# Gathering those facts on the real Target (session state, resolution, .NET
# and git presence) is a separate step -- see probe.ps1 -- kept apart from
# this file so that the judging below can be tested without a Target.

$script:MinimumWidth = 1024
$script:MinimumHeight = 768

# Get-ReadinessVerdict: turns captured probe facts about a Target into a
# verdict, per the Spec ("The Target"): ready when the Desktop session is
# active (console or Remote Desktop), the resolution is at least 1024x768,
# and both .NET and git are present. Read-only: this never changes the
# Target.
function Get-ReadinessVerdict {
    param(
        [Parameter(Mandatory)] [string] $SessionState, # 'Active' or 'Disconnected'
        [Parameter(Mandatory)] [int] $ResolutionWidth,
        [Parameter(Mandatory)] [int] $ResolutionHeight,
        [AllowNull()] [string] $DotNetVersion,
        [AllowNull()] [string] $GitVersion
    )

    $reasons = New-Object System.Collections.Generic.List[string]

    if ($SessionState -ne 'Active') {
        $reasons.Add("The Desktop session is disconnected (state: $SessionState). Reconnect it, then run 'clicktest check' again.")
    }
    if ($ResolutionWidth -lt $script:MinimumWidth -or $ResolutionHeight -lt $script:MinimumHeight) {
        $reasons.Add("Screen resolution ${ResolutionWidth}x${ResolutionHeight} is below the minimum ${script:MinimumWidth}x${script:MinimumHeight}.")
    }
    if ([string]::IsNullOrEmpty($DotNetVersion)) {
        $reasons.Add('.NET is not installed.')
    }
    if ([string]::IsNullOrEmpty($GitVersion)) {
        $reasons.Add('git is not installed.')
    }

    [PSCustomObject]@{
        Ready      = ($reasons.Count -eq 0)
        Resolution = "${ResolutionWidth}x${ResolutionHeight}"
        Reasons    = $reasons.ToArray()
    }
}

# Format-ReadinessReport: renders a verdict (from Get-ReadinessVerdict) as
# plain "KEY=value" lines, one per line, with no other output mixed in. This
# is the contract the bash side parses (lib/clicktest/check.sh); keeping it a
# fixed, simple shape avoids a JSON parser on the bash side.
function Format-ReadinessReport {
    param([Parameter(Mandatory)] [PSCustomObject] $Verdict)

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('READY=' + ($(if ($Verdict.Ready) { 'true' } else { 'false' })))
    $lines.Add("RESOLUTION=$($Verdict.Resolution)")
    foreach ($reason in $Verdict.Reasons) {
        $lines.Add("REASON=$reason")
    }
    $lines.ToArray()
}
