# Unit tests for lib/clicktest/win/Lock.ps1: the lock record, staleness,
# the wait loop on a real file in a temporary folder, and the cleanup of old
# run folders. Stop-StaleRun is replaced, so no process or task is touched.
#   powershell -NoProfile -File tests/clicktest/win_lock_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Lock.ps1')

$script:stopped = @()
function Stop-StaleRun { param($RunsDir, $RunId) $script:stopped += $RunId }

# Runs a block with the console captured; returns its result and the text.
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

# --- The record
$text = Format-LockRecord -RunId 'r1' -Caller 'me@mac' -StartEpoch 1000 -TimeoutSeconds 600
Assert-Eq "RUN_ID=r1`nCALLER=me@mac`nSTART_EPOCH=1000`nTIMEOUT_SECONDS=600" $text 'the record has the bash engine format'
$record = Read-LockRecord -Text $text
Assert-Eq 'r1' $record.RunId 'reads the run id back'
Assert-Eq 'me@mac' $record.Caller 'reads the caller back'
Assert-Eq 1000 $record.StartEpoch 'reads the start back'
Assert-Eq 600 $record.TimeoutSeconds 'reads the timeout back'
Assert-Eq 'r1' (Read-LockRecord -Text $text.Replace("`n", "`r`n")).RunId 'reads a record with CRLF line ends'
Assert-True ($null -eq (Read-LockRecord -Text '')) 'an empty file has no record'
Assert-True ($null -eq (Read-LockRecord -Text $null)) 'no text has no record'
Assert-True ($null -eq (Read-LockRecord -Text 'garbage')) 'text without RUN_ID has no record'
Assert-True ($null -eq (Read-LockRecord -Text "RUN_ID=r1`nSTART_EPOCH=soon")) 'a record without a numeric start is unreadable'

# --- Staleness
Assert-True (-not (Test-LockStale -Record $record -NowEpoch 1720 -FileAgeSeconds 0)) 'not stale at exactly timeout plus grace'
Assert-True (Test-LockStale -Record $record -NowEpoch 1721 -FileAgeSeconds 0) 'stale after timeout plus grace'
Assert-True (-not (Test-LockStale -Record $null -NowEpoch 0 -FileAgeSeconds 5)) 'an unreadable lock file is held while young'
Assert-True (Test-LockStale -Record $null -NowEpoch 0 -FileAgeSeconds 121) 'an unreadable lock file is stale by its age'

Assert-True ((Get-LockHolder -Record $record) -like 'me@mac (run r1) since 1970-01-01T00:16:40Z') 'the holder is named with caller, run and start'
Assert-True ((Get-LockHolder -Record $null) -like '*unreadable*') 'an unreadable lock file is named as such'

# --- The wait loop, on a real file
$folder = New-TestFolder
try {
    $lockPath = Join-Path $folder 'sub/lock.txt'
    $got = Enter-RunLock -LockPath $lockPath -RunId 'mine' -Caller 'me@pc' -TimeoutSeconds 60 -WaitSeconds 5
    Assert-True $got 'takes a free lock, creating the folder'
    Assert-Eq 'mine' (Read-LockRecord -Text ([IO.File]::ReadAllText($lockPath))).RunId 'the lock file holds this run'

    Exit-RunLock -LockPath $lockPath -RunId 'other'
    Assert-True (Test-Path -LiteralPath $lockPath) 'release leaves a lock that another run holds'
    Exit-RunLock -LockPath $lockPath -RunId 'mine'
    Assert-True (-not (Test-Path -LiteralPath $lockPath)) 'release removes this run''s lock'
    Exit-RunLock -LockPath $lockPath -RunId 'mine'
    Assert-True $true 'release twice is fine'

    # Held by a live run: waits, names the holder, gives up.
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    [IO.File]::WriteAllText($lockPath, (Format-LockRecord -RunId 'busy' -Caller 'you@mac' -StartEpoch $now -TimeoutSeconds 600))
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $out = Invoke-Captured { Enter-RunLock -LockPath $lockPath -RunId 'mine' -Caller 'me@pc' -TimeoutSeconds 60 -WaitSeconds 2 -PollSeconds 1 }
    Assert-True (-not $out.Result) 'gives up on a live lock after the wait'
    Assert-True ($watch.Elapsed.TotalSeconds -ge 2) 'waited the whole wait before giving up'
    Assert-True ($out.Text -like '*Target busy: held by you@mac (run busy)*') 'names the holder when it starts waiting'
    Assert-True ($out.Text -like '*Gave up waiting*') 'says it gave up'

    # An empty lock file: held while young, no busy loop.
    [IO.File]::WriteAllText($lockPath, '')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $out = Invoke-Captured { Enter-RunLock -LockPath $lockPath -RunId 'mine' -Caller 'me@pc' -TimeoutSeconds 60 -WaitSeconds 2 -PollSeconds 1 }
    Assert-True (-not $out.Result) 'an empty young lock file counts as held'
    Assert-True ($watch.Elapsed.TotalSeconds -ge 2) 'an empty lock file is waited on, not spun on'
    Assert-True ($out.Text -like '*unreadable*') 'an empty lock file is named as unreadable'

    # An empty, old lock file is stale: taken over.
    (Get-Item -LiteralPath $lockPath).LastWriteTimeUtc = [DateTime]::UtcNow.AddMinutes(-5)
    $out = Invoke-Captured { Enter-RunLock -LockPath $lockPath -RunId 'mine' -Caller 'me@pc' -TimeoutSeconds 60 -WaitSeconds 2 -PollSeconds 1 }
    Assert-True $out.Result 'takes over an old unreadable lock file'
    Assert-True ($out.Text -like '*stale*') 'says the lock was stale'
    Exit-RunLock -LockPath $lockPath -RunId 'mine'

    # A stale record: its run is ended, then the lock is taken.
    [IO.File]::WriteAllText($lockPath, (Format-LockRecord -RunId 'dead' -Caller 'you@mac' -StartEpoch ($now - 1000) -TimeoutSeconds 60))
    $out = Invoke-Captured { Enter-RunLock -LockPath $lockPath -RunId 'mine' -Caller 'me@pc' -TimeoutSeconds 60 -WaitSeconds 2 -PollSeconds 1 -RunsDir $folder }
    Assert-True $out.Result 'takes over a stale lock'
    Assert-True ($script:stopped -contains 'dead') 'ends the stale run first'
    Assert-Eq 'mine' (Read-LockRecord -Text ([IO.File]::ReadAllText($lockPath))).RunId 'the lock now holds this run'
} finally {
    Remove-Item -LiteralPath $folder -Recurse -Force
}

# --- Old run folders
$runs = New-TestFolder
try {
    foreach ($name in 'old', 'old-holder', 'old-current', 'new') {
        New-Item -ItemType Directory -Path (Join-Path $runs $name) | Out-Null
    }
    foreach ($name in 'old', 'old-holder', 'old-current') {
        (Get-Item -LiteralPath (Join-Path $runs $name)).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-25)
    }
    Remove-OldRunFolders -RunsDir $runs -Spare @('old-holder', 'old-current')
    $left = @(Get-ChildItem -LiteralPath $runs | ForEach-Object { $_.Name } | Sort-Object)
    Assert-Eq 'new,old-current,old-holder' ($left -join ',') 'deletes folders older than 24 hours except the spared ones'
    Remove-OldRunFolders -RunsDir (Join-Path $runs 'missing') -Spare @()
    Assert-True $true 'a missing runs folder is fine'
} finally {
    Remove-Item -LiteralPath $runs -Recurse -Force
}

Complete-Tests
