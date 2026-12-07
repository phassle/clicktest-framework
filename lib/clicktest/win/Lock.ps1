# The lock that queues runs on one machine: one Desktop session has one mouse.
# It covers only the test step. The record format is the bash engine's, so
# both engines queue on the same file. See docs/adr/0007-queue-lock-and-isolation.md.

# A lock is stale once older than its own timeout plus this grace. An
# unreadable lock file (empty, or cut short) is stale once its file is this
# old: a run writes its record within milliseconds of creating the file.
$script:LockGraceSeconds = 120

function Get-UnixNow { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }

function Format-LockRecord {
    param([string] $RunId, [string] $Caller, [long] $StartEpoch, [int] $TimeoutSeconds)
    "RUN_ID=$RunId`nCALLER=$Caller`nSTART_EPOCH=$StartEpoch`nTIMEOUT_SECONDS=$TimeoutSeconds"
}

# Returns $null when the text is not a whole record.
function Read-LockRecord {
    param([AllowNull()] [AllowEmptyString()] [string] $Text)
    $fields = @{}
    foreach ($line in ("$Text" -split "`r?`n")) {
        if ($line -match '^([A-Z_]+)=(.*)$') { $fields[$Matches[1]] = $Matches[2] }
    }
    if (-not $fields['RUN_ID'] -or $fields['START_EPOCH'] -notmatch '^\d+$' -or $fields['TIMEOUT_SECONDS'] -notmatch '^\d+$') {
        return $null
    }
    [PSCustomObject]@{
        RunId          = $fields['RUN_ID']
        Caller         = $fields['CALLER']
        StartEpoch     = [long]$fields['START_EPOCH']
        TimeoutSeconds = [int]$fields['TIMEOUT_SECONDS']
    }
}

function Test-LockStale {
    param($Record, [long] $NowEpoch, [double] $FileAgeSeconds)
    if ($null -eq $Record) { return ($FileAgeSeconds -gt $script:LockGraceSeconds) }
    ($NowEpoch - $Record.StartEpoch) -gt ($Record.TimeoutSeconds + $script:LockGraceSeconds)
}

function Get-LockHolder {
    param($Record)
    if ($null -eq $Record) { return 'an unreadable lock file' }
    $since = [DateTimeOffset]::FromUnixTimeSeconds($Record.StartEpoch).UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
    "$($Record.Caller) (run $($Record.RunId)) since $since"
}

# CreateNew fails when the file exists, so two runs cannot both create it.
function New-LockFile {
    param([string] $Path, [string] $Content)
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    } catch [System.IO.IOException] {
        if (Test-Path -LiteralPath $Path) { return $false }
        throw
    }
    try {
        $bytes = [Text.Encoding]::ASCII.GetBytes($Content)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Dispose()
    }
    $true
}

# Returns $true once this run holds the lock, $false when WaitSeconds passed
# first. Names the holder when it starts waiting and every ReportSeconds.
function Enter-RunLock {
    param(
        [Parameter(Mandatory = $true)] [string] $LockPath,
        [Parameter(Mandatory = $true)] [string] $RunId,
        [string] $Caller = 'unknown',
        [int] $TimeoutSeconds = 600,
        [int] $WaitSeconds = 900,
        [string] $RunsDir = 'C:/clicktest/runs',
        [int] $PollSeconds = 5,
        [int] $ReportSeconds = 30
    )
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $LockPath) | Out-Null
    $waited = [Diagnostics.Stopwatch]::StartNew()
    $lastReport = $null
    while ($true) {
        $content = Format-LockRecord -RunId $RunId -Caller $Caller -StartEpoch (Get-UnixNow) -TimeoutSeconds $TimeoutSeconds
        if (New-LockFile -Path $LockPath -Content $content) { return $true }

        $file = Get-Item -LiteralPath $LockPath -ErrorAction SilentlyContinue
        if (-not $file) { continue } # released between the two calls
        $text = $null
        try { $text = [IO.File]::ReadAllText($LockPath) } catch { $text = $null }
        $record = Read-LockRecord -Text $text
        $holder = Get-LockHolder -Record $record

        if (Test-LockStale -Record $record -NowEpoch (Get-UnixNow) -FileAgeSeconds ([DateTime]::UtcNow - $file.LastWriteTimeUtc).TotalSeconds) {
            [Console]::Out.WriteLine("The lock held by $holder is stale. Taking over: ending its task and processes.")
            if ($record) { Stop-StaleRun -RunsDir $RunsDir -RunId $record.RunId }
            Remove-Item -LiteralPath $LockPath -Force -ErrorAction SilentlyContinue
            continue
        }
        if ($null -eq $lastReport) {
            [Console]::Out.WriteLine("Target busy: held by $holder. Waiting...")
            $lastReport = $waited.Elapsed.TotalSeconds
        } elseif ($waited.Elapsed.TotalSeconds - $lastReport -ge $ReportSeconds) {
            [Console]::Out.WriteLine("Still waiting for the Target: held by $holder.")
            $lastReport = $waited.Elapsed.TotalSeconds
        }
        if ($waited.Elapsed.TotalSeconds -ge $WaitSeconds) {
            [Console]::Error.WriteLine("Gave up waiting for the Target after $([int]$waited.Elapsed.TotalSeconds)s; still held by $holder.")
            return $false
        }
        Start-Sleep -Seconds $PollSeconds
    }
}

# Removes the lock only if this run holds it. Safe to call twice.
function Exit-RunLock {
    param([Parameter(Mandatory = $true)] [string] $LockPath, [Parameter(Mandatory = $true)] [string] $RunId)
    if (-not (Test-Path -LiteralPath $LockPath)) { return }
    $record = Read-LockRecord -Text ([IO.File]::ReadAllText($LockPath))
    if ($record -and $record.RunId -eq $RunId) { Remove-Item -LiteralPath $LockPath -Force -ErrorAction SilentlyContinue }
}

# Kills the run's process trees (its engine and steps), then ends and
# deletes its tasks. schtasks /end alone does not reach dotnet and testhost
# under the task. pid.txt is where a bash engine run keeps its pid.
function Stop-StaleRun {
    param([string] $RunsDir, [string] $RunId)
    $runDir = Join-Path $RunsDir $RunId
    $pidFiles = @(Get-ChildItem -LiteralPath $runDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.pid' -or $_.Name -eq 'pid.txt' })
    foreach ($file in $pidFiles) {
        $id = Read-StepPid -PidFile $file.FullName
        if ($id -and $id -ne $PID) { Stop-ProcessTree -Id $id }
        Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
    }
    foreach ($task in "clicktest-$RunId", "clicktest-$RunId-shot") { Remove-DesktopTask -TaskName $task }
}

# `Clicktest.ps1 stop`: ends an interrupted run from outside it and removes
# its run folder. Safe to call twice, and after the run has finished.
function Stop-Run {
    param([Parameter(Mandatory = $true)] [string] $Root, [Parameter(Mandatory = $true)] [string] $RunId)
    $runsDir = Join-Path $Root 'runs'
    Stop-StaleRun -RunsDir $runsDir -RunId $RunId
    Exit-RunLock -LockPath (Join-Path $Root 'lock.txt') -RunId $RunId
    # Killed processes take a moment to let go of their files.
    $runDir = Join-Path $runsDir $RunId
    for ($try = 0; $try -lt 15 -and (Test-Path -LiteralPath $runDir); $try++) {
        Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $runDir) { Start-Sleep -Seconds 1 }
    }
}

# Deletes run folders older than 24 hours, except the spared run ids.
function Remove-OldRunFolders {
    param([Parameter(Mandatory = $true)] [string] $RunsDir, [string[]] $Spare = @())
    $cutoff = [DateTime]::UtcNow.AddHours(-24)
    Get-ChildItem -LiteralPath $RunsDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { $Spare -notcontains $_.Name -and $_.LastWriteTimeUtc -lt $cutoff } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue }
}
