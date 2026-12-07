# Unit tests for the pure parts of lib/clicktest/win/Run.ps1: the run id,
# the options, the exit codes, and moving files into the Evidence folder.
#   powershell -NoProfile -File tests/clicktest/win_run_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Run.ps1')

# --- Run id
$at = [DateTime]::new(2026, 12, 2, 10, 15, 0, [DateTimeKind]::Utc)
Assert-Eq '20261202T101500Z-6c57b30-a3f9' (New-RunId -CommitShort '6c57b30' -NowUtc $at -Suffix 'a3f9') 'the run id is UTC time, commit and suffix'
Assert-True ((New-RunId -CommitShort 'nogit') -match '^\d{8}T\d{6}Z-nogit-[a-z0-9]{4}$') 'a generated run id has a four-character random suffix'
Assert-Eq '6c57b30' (Get-RunIdCommit -RunId '20261202T101500Z-6c57b30-a3f9') 'the commit is read back from a run id'

# --- Options
$options = Resolve-RunOptions -Timeout '' -Wait ''
Assert-Eq 600 $options.TimeoutSeconds 'the timeout defaults to 600 seconds'
Assert-Eq 900 $options.WaitSeconds 'the wait defaults to 15 minutes'
Assert-Eq '' $options.Problem 'defaults have no problem'
$options = Resolve-RunOptions -Timeout '30' -Wait '2'
Assert-Eq 30 $options.TimeoutSeconds '--timeout is in seconds'
Assert-Eq 120 $options.WaitSeconds '--wait is in minutes'
foreach ($bad in '0', '-5', 'abc', '1.5', '05') {
    Assert-True ((Resolve-RunOptions -Timeout $bad -Wait '').Problem -like '*--timeout*') "a --timeout of '$bad' is refused"
    Assert-True ((Resolve-RunOptions -Timeout '' -Wait $bad).Problem -like '*--wait*') "a --wait of '$bad' is refused"
}

# --- Exit codes
Assert-Eq 0 (Get-StepExitCode -TimedOut $false -ExitText '0' -FailCode 1) 'exit 0 passes'
Assert-Eq 1 (Get-StepExitCode -TimedOut $false -ExitText '1' -FailCode 1) 'a failing test step is 1'
Assert-Eq 1 (Get-StepExitCode -TimedOut $false -ExitText '-1' -FailCode 1) 'a negative exit code is a failure'
Assert-Eq 2 (Get-StepExitCode -TimedOut $false -ExitText '1' -FailCode 2) 'a failing build is 2'
Assert-Eq 4 (Get-StepExitCode -TimedOut $true -ExitText $null -FailCode 1) 'a timeout is 4'
Assert-Eq 3 (Get-StepExitCode -TimedOut $false -ExitText $null -FailCode 1) 'no exit code is an infrastructure failure'
Assert-Eq 3 (Get-StepExitCode -TimedOut $false -ExitText '' -FailCode 1) 'an empty exit code is an infrastructure failure'
Assert-Eq 3 (Get-StepExitCode -TimedOut $false -ExitText 'none' -FailCode 1) 'a step that could not start is an infrastructure failure'

# --- Evidence
$paths = Get-EvidencePaths -SourceDir 'C:/src' -RunId 'r1'
Assert-Eq 'evidence/r1' $paths.Relative 'the Evidence line names evidence/<run-id>'
Assert-True ($paths.Full -match '^C:/src[\\/]evidence[\\/]r1$') "Evidence lives under the source folder (got '$($paths.Full)')"

$folder = New-TestFolder
try {
    $from = Join-Path $folder 'trx'
    $to = Join-Path $folder 'evidence'
    New-Item -ItemType Directory -Path $from, $to, (Join-Path $from 'machine_run') | Out-Null
    Set-Content -LiteralPath (Join-Path $from 'test-results.trx') -Value 'x'
    Set-Content -LiteralPath (Join-Path $from '.hidden') -Value 'x'
    Set-Content -LiteralPath (Join-Path (Join-Path $from 'machine_run') 'a.png') -Value 'x'
    Move-IntoEvidence -From $from -To $to
    Assert-True (Test-Path -LiteralPath (Join-Path $to 'test-results.trx')) 'the TRX report moves into Evidence'
    Assert-True (Test-Path -LiteralPath (Join-Path $to '.hidden')) 'dotfiles move too'
    Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $to 'machine_run') 'a.png')) 'folders move whole'
    Move-IntoEvidence -From (Join-Path $folder 'missing') -To $to
    Assert-True $true 'a missing folder moves nothing'
} finally {
    Remove-Item -LiteralPath $folder -Recurse -Force
}

Complete-Tests
