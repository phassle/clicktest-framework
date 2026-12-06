# Pins infra/azure/bootstrap.ps1's embedded copy of Get-ActiveSessionId
# (written out as the "Disconnect to console" shortcut's script, run
# standalone on the Target long after bootstrap -- see the comment above it)
# to stay byte-identical to the tested original in
# lib/clicktest/restore_judge.ps1. bootstrap.ps1 itself cannot be unit-tested
# the normal way (it only runs for real against a fresh Windows machine), so
# this is the cheaper alternative: if the two functions ever drift apart,
# this fails instead of the drift going unnoticed until someone's Remote
# Desktop session is left locked. No Pester (not installed); a small
# hand-rolled assertion harness, the same pattern as restore_judge_test.ps1.
# Run with:
#   pwsh -NoProfile -File tests/azure/bootstrap_disconnect_script_test.ps1
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $here)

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

# Extracts the text of "function Get-ActiveSessionId { ... }" (the whole
# declaration, matching braces assumed not to nest inside it -- true of both
# copies today) out of a file's raw text.
function Get-FunctionText {
    param([string] $Path)

    $text = Get-Content -Path $Path -Raw
    $start = $text.IndexOf('function Get-ActiveSessionId {')
    if ($start -lt 0) {
        throw "No 'function Get-ActiveSessionId {' found in $Path"
    }
    $end = $text.IndexOf("`n}", $start)
    if ($end -lt 0) {
        throw "No closing brace found for Get-ActiveSessionId in $Path"
    }
    return $text.Substring($start, $end - $start + 2)
}

$originalPath = Join-Path $repoRoot 'lib/clicktest/restore_judge.ps1'
$bootstrapPath = Join-Path $repoRoot 'infra/azure/bootstrap.ps1'

$originalText = Get-FunctionText -Path $originalPath
$bootstrapText = Get-FunctionText -Path $bootstrapPath

Assert-True ($originalText -ceq $bootstrapText) `
    "infra/azure/bootstrap.ps1's embedded Get-ActiveSessionId is byte-identical to lib/clicktest/restore_judge.ps1's"

Write-Output ''
Write-Output "$script:testsRun tests, $script:failures failures"
if ($script:failures -gt 0) { exit 1 } else { exit 0 }
