# Unit tests for lib/clicktest/restore_judge.ps1: the pure part of
# `clicktest restore` that finds which session to move to the console, given
# already-captured `quser`-style text. No Pester (not installed); a small
# hand-rolled assertion harness, the same pattern as judge_test.ps1. Pure
# logic, no Windows-only cmdlets, so it runs under pwsh on a Mac. Run with:
#   pwsh -NoProfile -File tests/clicktest/restore_judge_test.ps1
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $here)
. (Join-Path $repoRoot 'lib/clicktest/restore_judge.ps1')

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

function Assert-Eq {
    param($Expected, $Actual, [string] $Message)
    Assert-True ($Expected -eq $Actual) "$Message (expected '$Expected', got '$Actual')"
}

# A disconnected RDP session reconnecting would show as Active once
# reconnected; here we test the ordinary `quser` shape: a header row, then
# one data row per session, STATE holding "Active" or "Disc".
$activeConsole = @(
    ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME',
    '>agent                 console             1  Active      .     12/2/2026 9:00 AM'
)
Assert-Eq '1' (Get-ActiveSessionId -QuserLines $activeConsole) 'finds the session id of a single Active console session'

$activeRdp = @(
    ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME',
    '>agent                 rdp-tcp#12          2  Active      .     12/2/2026 9:00 AM'
)
Assert-Eq '2' (Get-ActiveSessionId -QuserLines $activeRdp) 'finds the session id of a single Active Remote Desktop session'

$disconnected = @(
    ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME',
    ' agent                                     2  Disc        .     12/2/2026 9:00 AM'
)
Assert-Eq $null (Get-ActiveSessionId -QuserLines $disconnected) 'returns nothing when every session is disconnected'

$mixed = @(
    ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME',
    ' otheruser                                 1  Disc        .     12/1/2026 8:00 AM',
    '>agent                 rdp-tcp#5           3  Active      .     12/2/2026 9:00 AM'
)
Assert-Eq '3' (Get-ActiveSessionId -QuserLines $mixed) 'picks the Active row, skipping a Disconnected one that comes first'

Assert-Eq $null (Get-ActiveSessionId -QuserLines @()) 'returns nothing for no sessions at all (quser printed nothing)'
Assert-Eq $null (Get-ActiveSessionId -QuserLines $null) 'returns nothing when passed $null'

$headerOnly = @(' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME')
Assert-Eq $null (Get-ActiveSessionId -QuserLines $headerOnly) 'returns nothing when there is only a header row'

Write-Output ''
Write-Output "$script:testsRun tests, $script:failures failures"
if ($script:failures -gt 0) { exit 1 } else { exit 0 }
