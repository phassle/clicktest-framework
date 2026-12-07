# Unit tests for lib/clicktest/win/Restore.ps1: when restore is refused,
# when there is nothing to do, when a reboot can help and when it cannot.
#   powershell -NoProfile -File tests/clicktest/win_restore_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
foreach ($part in 'Readiness', 'Lock', 'Run', 'Restore') { . (Join-Path $repoRoot "lib/clicktest/win/$part.ps1") }

function Invoke-Captured {
    param([scriptblock] $Block)
    $writer = New-Object System.IO.StringWriter
    $out = [Console]::Out
    $err = [Console]::Error
    [Console]::SetOut($writer)
    [Console]::SetError($writer)
    try { $result = & $Block } finally { [Console]::SetOut($out); [Console]::SetError($err) }
    [PSCustomObject]@{ Result = $result; Text = $writer.ToString() }
}

$setupScreen = 'WWAHost.exe -ServerName:App.wwa in session 1'
function New-Facts {
    param($Session = 'Active', $Git = 'git version 2.47.0', $SetupScreens = @())
    [PSCustomObject]@{ SessionState = $Session; Width = 1280; Height = 1024; DotNetVersion = '10.0.100'; GitVersion = $Git; SetupScreens = $SetupScreens }
}

# --- The lock
$live = Read-LockRecord -Text (Format-LockRecord -RunId 'r1' -Caller 'me@mac' -StartEpoch 1000 -TimeoutSeconds 600)
Assert-True (-not (Test-RestoreBlocked -LockExists $false -NowEpoch 1100)) 'no lock does not block'
Assert-True (Test-RestoreBlocked -LockExists $true -LockRecord $live -NowEpoch 1100) 'a live lock blocks'
Assert-True (-not (Test-RestoreBlocked -LockExists $true -LockRecord $live -NowEpoch 1100 -Force $true)) '--force passes a live lock'
Assert-True (-not (Test-RestoreBlocked -LockExists $true -LockRecord $live -NowEpoch 5000)) 'a stale lock does not block'
Assert-True (Test-RestoreBlocked -LockExists $true -LockRecord $null -LockFileAgeSeconds 10) 'an unreadable lock file that is new blocks'
Assert-True (-not (Test-RestoreBlocked -LockExists $true -LockRecord $null -LockFileAgeSeconds 600)) 'an unreadable lock file that is old does not'

# --- The whole decision, with a lock folder of its own
$root = New-TestFolder
try {
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts) }
    Assert-Eq 0 $run.Result 'a ready Target needs nothing'
    Assert-True ($run.Text -like '*Resolution: 1280x1024*Target is ready.*') "it says so, as check does (got '$($run.Text)')"

    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -Session 'Disconnected') }
    Assert-Eq $script:RebootNeededCode $run.Result 'a disconnected session needs a reboot'
    Assert-True ($run.Text -like '*Target is not ready:*disconnected*') 'it says why'
    Assert-True ($run.Text -notlike '*clicktest restore --target*') 'it does not tell restore to run restore'

    # Only reasons a reboot cannot fix: no reboot, the reasons with their fixes, 3.
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -SetupScreens @($setupScreen)) }
    Assert-Eq 3 $run.Result 'a setup screen alone is 3, without a reboot'
    Assert-True ($run.Text -like "*Target is not ready:*$setupScreen*Click through it once*") "it names the setup screen and its fix (got '$($run.Text)')"
    Assert-True ($run.Text -like '*A reboot does not fix this*') 'it says why it does not reboot'
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -Git $null) }
    Assert-Eq 3 $run.Result 'missing git is 3, without a reboot'
    Assert-True ($run.Text -like '*git is not installed.*bootstrap.ps1*') "it names missing git and its fix (got '$($run.Text)')"
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -Session 'Unknown') }
    Assert-Eq 3 $run.Result 'a session state quser cannot read is 3: a reboot does not install quser'

    # Both kinds: a reboot, and the client reports what is still not ready.
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -Session 'Disconnected' -SetupScreens @($setupScreen)) }
    Assert-Eq $script:RebootNeededCode $run.Result 'a disconnected session and a setup screen need a reboot'
    Assert-True ($run.Text -like "*disconnected*$setupScreen*") "it names both reasons (got '$($run.Text)')"

    $lockText = Format-LockRecord -RunId 'r9' -Caller 'other@box' -StartEpoch (Get-UnixNow) -TimeoutSeconds 600
    Set-Content -LiteralPath (Join-Path $root 'lock.txt') -Value $lockText -NoNewline
    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Facts (New-Facts -Session 'Disconnected') }
    Assert-Eq 6 $run.Result 'a live lock refuses with 6'
    Assert-True ($run.Text -like "*busy: a live lock is held by other@box (run r9)*--force*") "it names the holder (got '$($run.Text)')"

    $run = Invoke-Captured { Invoke-ClicktestRestore -Target 'ssh://agent@host' -Root $root -Force $true -Facts (New-Facts -Session 'Disconnected') }
    Assert-Eq $script:RebootNeededCode $run.Result '--force goes on to the check'
    Assert-True (Test-Path -LiteralPath (Join-Path $root 'lock.txt')) 'restore leaves the lock alone'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Complete-Tests
