# Unit tests for lib/clicktest/judge.ps1: the Readiness check's verdict logic,
# given captured probe output. No Pester (not installed); a small hand-rolled
# assertion harness keeps this dependency-free. Pure logic, no Windows-only
# cmdlets, so it runs under pwsh on a Mac. Run with:
#   pwsh -NoProfile -File tests/clicktest/judge_test.ps1
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $here)
. (Join-Path $repoRoot 'lib/clicktest/judge.ps1')

$script:testsRun = 0
$script:failures = 0

function Assert-True {
    param([bool] $Condition, [string] $Message)
    $script:testsRun++
    if ($Condition) {
        Write-Output "PASS: $Message"
    } else {
        Write-Output "FAIL: $Message"
        $script:failures++
    }
}

function Assert-Contains {
    param([string[]] $Reasons, [string] $Needle, [string] $Message)
    Assert-True (($Reasons -join "`n") -like "*$Needle*") $Message
}

# A fully ready Target: active console session, resolution at the minimum,
# .NET and git both present.
$ready = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 1024 -ResolutionHeight 768 `
    -DotNetVersion '8.0.100' -GitVersion '2.47.0'
Assert-True $ready.Ready 'a session active on the console, at 1024x768, with .NET and git, is Ready'
Assert-True ($ready.Reasons.Count -eq 0) 'a ready verdict has no reasons'
Assert-True ($ready.Resolution -eq '1024x768') 'the verdict reports the resolution even when ready'

# Active over Remote Desktop also passes (the Spec: "active on the console or
# over Remote Desktop").
$rdp = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 1920 -ResolutionHeight 1080 `
    -DotNetVersion '8.0.100' -GitVersion '2.47.0'
Assert-True $rdp.Ready 'a session active over Remote Desktop is Ready'

# Disconnected fails.
$disconnected = Get-ReadinessVerdict -SessionState 'Disconnected' -ResolutionWidth 1920 -ResolutionHeight 1080 `
    -DotNetVersion '8.0.100' -GitVersion '2.47.0'
Assert-True (-not $disconnected.Ready) 'a disconnected session is not Ready'
Assert-Contains $disconnected.Reasons 'disconnected' 'the disconnected verdict says so'

# Below 1024x768 fails and reports the resolution.
$tooSmall = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 800 -ResolutionHeight 600 `
    -DotNetVersion '8.0.100' -GitVersion '2.47.0'
Assert-True (-not $tooSmall.Ready) 'a resolution below 1024x768 is not Ready'
Assert-True ($tooSmall.Resolution -eq '800x600') 'the too-small verdict reports the actual resolution'
Assert-Contains $tooSmall.Reasons '1024' 'the too-small verdict names the minimum resolution'

# Exactly at the width boundary but short on height still fails.
$shortHeight = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 1280 -ResolutionHeight 720 `
    -DotNetVersion '8.0.100' -GitVersion '2.47.0'
Assert-True (-not $shortHeight.Ready) '1280x720 fails because the height is below 768'

# Missing .NET fails, with a clear reason.
$noDotNet = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 1920 -ResolutionHeight 1080 `
    -DotNetVersion $null -GitVersion '2.47.0'
Assert-True (-not $noDotNet.Ready) 'a Target with no .NET is not Ready'
Assert-Contains $noDotNet.Reasons '.NET' 'the no-.NET verdict names .NET'

# Missing git fails, with a clear reason.
$noGit = Get-ReadinessVerdict -SessionState 'Active' -ResolutionWidth 1920 -ResolutionHeight 1080 `
    -DotNetVersion '8.0.100' -GitVersion $null
Assert-True (-not $noGit.Ready) 'a Target with no git is not Ready'
Assert-Contains $noGit.Reasons 'git' 'the no-git verdict names git'

# Several broken preconditions at once are all reported, not just the first.
$everythingWrong = Get-ReadinessVerdict -SessionState 'Disconnected' -ResolutionWidth 640 -ResolutionHeight 480 `
    -DotNetVersion $null -GitVersion $null
Assert-True (-not $everythingWrong.Ready) 'a Target broken on every precondition is not Ready'
Assert-True ($everythingWrong.Reasons.Count -eq 4) "every broken precondition gets its own reason (got $($everythingWrong.Reasons.Count))"

# Format-ReadinessReport renders a verdict as the plain key=value lines the
# bash side parses (see lib/clicktest/check.sh and tests/clicktest/check_test.sh).
$lines = Format-ReadinessReport -Verdict $ready
Assert-True ($lines -contains 'READY=true') 'Format-ReadinessReport renders READY=true for a ready verdict'
Assert-True ($lines -contains 'RESOLUTION=1024x768') 'Format-ReadinessReport renders the resolution'

$lines = Format-ReadinessReport -Verdict $everythingWrong
Assert-True ($lines -contains 'READY=false') 'Format-ReadinessReport renders READY=false for a broken verdict'
Assert-True (($lines | Where-Object { $_ -like 'REASON=*' }).Count -eq 4) 'Format-ReadinessReport renders one REASON= line per reason'

Write-Output ''
Write-Output "$script:testsRun tests, $script:failures failures"
if ($script:failures -gt 0) { exit 1 } else { exit 0 }
