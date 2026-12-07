# The Readiness check's verdict: pure functions over facts that probe.ps1
# gathers on the Target. They run under pwsh on any OS, so they are unit-tested
# without a Target (tests/clicktest/judge_test.ps1).

$script:MinimumWidth = 1024
$script:MinimumHeight = 768

# Get-ReadinessVerdict: ready when a Desktop session is active (console or
# Remote Desktop), the resolution is at least 1024x768, and .NET and git are
# installed. Any SessionState other than 'Active' counts as not ready.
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

# Format-ReadinessReport: prints the verdict as KEY=value lines, which
# parse_readiness_report in check.sh reads. Bash then needs no JSON parser.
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
