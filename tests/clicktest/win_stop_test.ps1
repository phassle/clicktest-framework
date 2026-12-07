# Unit tests for Stop-Run in lib/clicktest/win/Lock.ps1: what
# `Clicktest.ps1 stop` does for an interrupted run. A real child process
# stands in for the run's step.
#   powershell -NoProfile -File tests/clicktest/win_stop_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Desktop.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Lock.ps1')

$root = New-TestFolder
try {
    $lockPath = Join-Path $root 'lock.txt'
    $runDir = Join-Path (Join-Path $root 'runs') 'r1'
    New-Item -ItemType Directory -Path $runDir | Out-Null
    $shell = (Get-Process -Id $PID).Path
    $step = Start-Process -FilePath $shell -ArgumentList '-NoProfile', '-Command', 'Start-Sleep -Seconds 120' -PassThru
    Set-Content -LiteralPath (Join-Path $runDir 'test.pid') -Value $step.Id -NoNewline
    [IO.File]::WriteAllText($lockPath, (Format-LockRecord -RunId 'r1' -Caller 'me@mac' -StartEpoch 1 -TimeoutSeconds 600))

    Stop-Run -Root $root -RunId 'r1'
    Start-Sleep -Seconds 1
    Assert-True ($null -eq (Get-Process -Id $step.Id -ErrorAction SilentlyContinue)) 'the run''s step is killed'
    Assert-True (-not (Test-Path -LiteralPath $lockPath)) 'the run''s own lock is released'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $runDir 'test.pid'))) 'its pid files are removed, so a reused pid is never killed later'

    Stop-Run -Root $root -RunId 'r1'
    Assert-True $true 'stopping twice is fine'

    [IO.File]::WriteAllText($lockPath, (Format-LockRecord -RunId 'other' -Caller 'you@pc' -StartEpoch 1 -TimeoutSeconds 600))
    Stop-Run -Root $root -RunId 'r1'
    Assert-True (Test-Path -LiteralPath $lockPath) 'a lock another run holds is left alone'

    Stop-Run -Root $root -RunId 'never-started'
    Assert-True $true 'stopping a run with no folder is fine'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Complete-Tests
