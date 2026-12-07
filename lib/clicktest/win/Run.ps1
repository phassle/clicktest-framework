# `clicktest run` on this machine: build, lock, Readiness check, test,
# Evidence, exit code. Exit codes: 0 passed, 1 a Click test failed, 2 the
# build failed, 3 not ready or a step gave no exit code, 4 timed out, 5 a
# wrong call, 6 gave up waiting for the lock. See docs/run-command.md.

function New-RunId {
    param([string] $CommitShort, [DateTime] $NowUtc = [DateTime]::UtcNow, [string] $Suffix = '')
    if (-not $Suffix) {
        $chars = 'abcdefghijklmnopqrstuvwxyz0123456789'
        $Suffix = -join (1..4 | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] })
    }
    $time = $NowUtc.ToString("yyyyMMdd'T'HHmmss'Z'", [Globalization.CultureInfo]::InvariantCulture)
    "$time-$CommitShort-$Suffix"
}

function Get-RunIdCommit {
    param([string] $RunId)
    ($RunId -split '-')[1]
}

function Get-CommitShort {
    param([string] $SourceDir)
    $sha = "$(& git -C $SourceDir rev-parse --short HEAD 2>$null)".Trim()
    if ($LASTEXITCODE -ne 0 -or -not $sha) { return 'nogit' }
    $sha
}

function Resolve-RunOptions {
    param([string] $Timeout = '', [string] $Wait = '')
    $options = [PSCustomObject]@{ TimeoutSeconds = 600; WaitSeconds = 900; Problem = '' }
    if ($Timeout) {
        if ($Timeout -match '^[1-9][0-9]*$') { $options.TimeoutSeconds = [int]$Timeout }
        else { $options.Problem = "Malformed --timeout: '$Timeout'. It must be a positive whole number of seconds." }
    }
    if ($Wait) {
        if ($Wait -match '^[1-9][0-9]*$') { $options.WaitSeconds = 60 * [int]$Wait }
        else { $options.Problem = "Malformed --wait: '$Wait'. It must be a positive whole number of minutes." }
    }
    $options
}

# A step that ended without an exit code (dotnet could not start, the
# runner died) is an infrastructure failure, not a failed test.
function Get-StepExitCode {
    param([bool] $TimedOut, [AllowNull()] [string] $ExitText, [int] $FailCode)
    if ($TimedOut) { return 4 }
    if ($ExitText -notmatch '^-?\d+$') { return 3 }
    if ([int]$ExitText -eq 0) { return 0 }
    $FailCode
}

function Get-EvidencePaths {
    param([string] $SourceDir, [string] $RunId)
    [PSCustomObject]@{
        Full     = [IO.Path]::Combine($SourceDir, 'evidence', $RunId)
        Relative = "evidence/$RunId"
    }
}

# Moves everything in From, dotfiles and folders included, into To.
function Move-IntoEvidence {
    param([string] $From, [string] $To)
    Get-ChildItem -LiteralPath $From -Force -ErrorAction SilentlyContinue |
        ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination $To -Force }
}

function Write-Problem {
    param([string[]] $Lines)
    foreach ($line in $Lines) { [Console]::Error.WriteLine($line) }
}

function Invoke-ClicktestCheck {
    param([string] $Target = 'local')
    $verdict = Get-ReadinessVerdict -Facts (Get-ReadinessFacts)
    foreach ($line in (Format-CheckReport -Verdict $verdict)) { [Console]::Out.WriteLine($line) }
    if ($verdict.Ready) { return 0 }
    Write-Problem (Format-NotReadyText -Verdict $verdict -Target $Target)
    3
}

# Root holds the lock file and the per-run folders. The run folder holds
# this run's step files; in ssh:// mode the source is sent into it as well.
function Invoke-ClicktestRun {
    param(
        [Parameter(Mandatory = $true)] [string] $SourceDir,
        [string] $Target = 'local',
        [string] $Timeout = '',
        [string] $Wait = '',
        [string] $RunId = '',
        [string] $Caller = '',
        [string] $Root = 'C:/clicktest'
    )
    $options = Resolve-RunOptions -Timeout $Timeout -Wait $Wait
    if ($options.Problem) { Write-Problem $options.Problem; return 5 }
    $config = Get-ClicktestConfig -SourceDir $SourceDir
    $problem = Get-MissingConfigMessage -Config $config
    if ($problem) { Write-Problem $problem; return 5 }
    if (-not $RunId) { $RunId = New-RunId -CommitShort (Get-CommitShort -SourceDir $SourceDir) }
    if (-not $Caller) { $Caller = "$env:USERNAME@$env:COMPUTERNAME" }

    $runsDir = Join-Path $Root 'runs'
    $runDir = Join-Path $runsDir $RunId
    $evidence = Get-EvidencePaths -SourceDir $SourceDir -RunId $RunId
    New-Item -ItemType Directory -Force -Path $evidence.Full, $runDir | Out-Null
    [Console]::Out.WriteLine("Run ${RunId}: target $Target, commit $(Get-RunIdCommit $RunId).")
    # So `Clicktest.ps1 stop` can end this engine if its caller goes away.
    $enginePid = Join-Path $runDir 'engine.pid'
    Set-Content -LiteralPath $enginePid -Value $PID -NoNewline
    try {
        $code = Invoke-RunSteps -SourceDir $SourceDir -Target $Target -Config $config -Options $options `
            -RunId $RunId -Caller $Caller -RunsDir $runsDir -RunDir $runDir -Evidence $evidence -LockPath (Join-Path $Root 'lock.txt')
    } finally {
        Remove-Item -LiteralPath $enginePid -Force -ErrorAction SilentlyContinue
        $insideRunDir = [IO.Path]::GetFullPath($SourceDir).StartsWith([IO.Path]::GetFullPath($runDir), [StringComparison]::OrdinalIgnoreCase)
        if (-not $insideRunDir) { Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    # The client prints the Evidence line, after the evidence page.
    Set-Content -LiteralPath (Join-Path $evidence.Full 'exit-code') -Value "exit-code: $code"
    $code
}

function Invoke-RunSteps {
    param($SourceDir, $Target, $Config, $Options, $RunId, $Caller, $RunsDir, $RunDir, $Evidence, $LockPath)
    $timeout = $Options.TimeoutSeconds
    $holder = $null
    if (Test-Path -LiteralPath $LockPath) { $holder = Read-LockRecord -Text ([IO.File]::ReadAllText($LockPath)) }
    $spare = @($RunId)
    if ($holder) { $spare += $holder.RunId }
    Remove-OldRunFolders -RunsDir $RunsDir -Spare $spare

    # The build needs no Desktop session, so it runs beside this process,
    # outside the lock.
    $solution = $Config['CLICKTEST_SOLUTION']
    $buildLog = "$($Evidence.Relative)/build-output.log"
    $build = Invoke-Step -WorkDir $RunDir -Name 'build' -TimeoutSeconds $timeout -Route 'Direct' -Job @{
        Commands         = @(@('dotnet', 'restore', $solution), @('dotnet', 'build', $solution, '--configuration', 'Release', '--no-restore'))
        Environment      = @{}
        WorkingDirectory = $SourceDir
        OutputLog        = Join-Path $Evidence.Full 'build-output.log'
    }
    $code = Get-StepExitCode -TimedOut $build.TimedOut -ExitText $build.ExitText -FailCode 2
    switch ($code) {
        2 { Write-Problem "Build failed (exit $($build.ExitText)). See $buildLog."; return 2 }
        3 { Write-Problem "The build gave no exit code: dotnet could not start or the step died. See $buildLog."; return 3 }
        4 { Write-Problem "The build did not finish within ${timeout}s and was killed. See $buildLog."; return 4 }
    }

    if (-not (Enter-RunLock -LockPath $LockPath -RunId $RunId -Caller $Caller -TimeoutSeconds $timeout -WaitSeconds $Options.WaitSeconds -RunsDir $RunsDir)) {
        return 6
    }
    $trxDir = Join-Path $RunDir 'trx'
    try {
        # After the lock, so it never judges a desktop another run is using.
        $verdict = Get-ReadinessVerdict -Facts (Get-ReadinessFacts)
        if (-not $verdict.Ready) {
            $text = Format-NotReadyText -Verdict $verdict -Target $Target
            Set-Content -LiteralPath (Join-Path $Evidence.Full 'not-ready.txt') -Value $text
            Write-Problem $text
            return 3
        }
        $route = Get-DesktopRoute -SessionId (Get-Process -Id $PID).SessionId
        # One project, not the solution: with a solution every test project
        # writes the same TRX file and only the last one survives.
        $test = Invoke-Step -WorkDir $RunDir -Name 'test' -TaskName "clicktest-$RunId" -Route $route -TimeoutSeconds $timeout `
            -ScreenshotOnTimeout (Join-Path $Evidence.Full 'timeout.png') -Job @{
            Commands         = @(, @('dotnet', 'test', $Config['CLICKTEST_PROJECT'], '--configuration', 'Release', '--no-build',
                    '--filter', $Config['CLICKTEST_FILTER'], '--logger', 'trx;LogFileName=test-results.trx', '--results-directory', $trxDir))
            Environment      = @{ CLICKTEST_EVIDENCE_DIR = $Evidence.Full }
            WorkingDirectory = $SourceDir
            OutputLog        = Join-Path $Evidence.Full 'output.log'
        }
    } finally {
        # Released before Evidence is collected: a waiting run needs only the desktop.
        Exit-RunLock -LockPath $LockPath -RunId $RunId
    }
    # vstest writes the TRX, and sometimes moved attachments, under its own
    # results folder. Whatever is there is kept, after a timeout too.
    Move-IntoEvidence -From $trxDir -To $Evidence.Full

    $code = Get-StepExitCode -TimedOut $test.TimedOut -ExitText $test.ExitText -FailCode 1
    switch ($code) {
        1 { Write-Problem "A Click test failed (exit $($test.ExitText)). See $($Evidence.Relative)." }
        3 { Write-Problem "The test step gave no exit code: dotnet could not start or the step died. See $($Evidence.Relative)/output.log." }
        4 { Write-Problem "Timed out after ${timeout}s waiting for the Click test." }
    }
    $code
}
