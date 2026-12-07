# The Target's side of `clicktest restore`: decides whether the Target needs
# a reboot. The client issues the reboot and waits for the Target to come
# back ready: moving a disconnected session to the console from an SSH
# shell never reconnects it, and a reboot with auto-logon does
# (docs/adr/0015-one-powershell-engine.md). Only the Desktop session is
# fixed by a reboot; for any other reason restore does not reboot.
# Needs Readiness.ps1, Lock.ps1 and Run.ps1 dot-sourced.

# Exit code that tells the client a reboot is needed. Never a user's exit code.
$script:RebootNeededCode = 10

# A live lock blocks restore unless forced; a stale or unreadable-and-old
# lock does not.
function Test-RestoreBlocked {
    param([bool] $LockExists, $LockRecord, [long] $NowEpoch, [double] $LockFileAgeSeconds, [bool] $Force)
    $LockExists -and -not $Force -and -not (Test-LockStale -Record $LockRecord -NowEpoch $NowEpoch -FileAgeSeconds $LockFileAgeSeconds)
}

# Returns 0 (ready), 3 (not ready, and a reboot does not fix it), 6 (busy)
# or RebootNeededCode, and says why.
function Invoke-ClicktestRestore {
    param([string] $Target = 'local', [bool] $Force = $false, [string] $Root = 'C:/clicktest', $Facts = $null)
    $lockPath = Join-Path $Root 'lock.txt'
    $lockExists = Test-Path -LiteralPath $lockPath
    $record = $null
    $age = 0
    if ($lockExists) {
        $record = Read-LockRecord -Text (Get-Content -LiteralPath $lockPath -Raw -ErrorAction SilentlyContinue)
        $age = ([DateTime]::UtcNow - (Get-Item -LiteralPath $lockPath).LastWriteTimeUtc).TotalSeconds
    }
    if (Test-RestoreBlocked -LockExists $lockExists -LockRecord $record -NowEpoch (Get-UnixNow) -LockFileAgeSeconds $age -Force $Force) {
        Write-Problem "The Target at '$Target' is busy: a live lock is held by $(Get-LockHolder -Record $record). 'clicktest restore' refuses while a run holds the Target; pass --force to override. An agent should never pass --force on its own."
        return 6
    }
    if ($null -eq $Facts) { $Facts = Get-ReadinessFacts }
    $verdict = Get-ReadinessVerdict -Facts $Facts
    if ($verdict.Ready) {
        foreach ($line in (Format-CheckReport -Verdict $verdict)) { [Console]::Out.WriteLine($line) }
        return 0
    }
    if (-not $verdict.RebootHelps) {
        Write-Problem (@(Format-NotReadyText -Verdict $verdict) + 'A reboot does not fix this. Fix it, then run clicktest check.')
        return 3
    }
    foreach ($line in (Format-NotReadyText -Verdict $verdict)) { [Console]::Out.WriteLine($line) }
    $script:RebootNeededCode
}
