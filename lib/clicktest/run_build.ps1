# Builds the commit `clicktest run` sent to the Target (ticket #43). Rendered
# by lib/clicktest/run.sh (token substitution via render_template) and run as
# a plain SSH command, not a scheduled task: the build needs no Desktop
# session, only the test step does (see run_wrapper.ps1).
#
# Ticket #50: the build has its own time limit (BUILD_TIMEOUT_SECONDS, the
# same value as `clicktest run`'s own --timeout), separate from the test
# step's -- a stuck `dotnet restore`/`dotnet build` used to be able to hang a
# run forever, with nothing to kill it (found live while proving the queue;
# see docs/known-limitations.md and docs/adr/0007-queue-lock-and-isolation.md
# for what was measured). Each phase (restore, then build) gets its own
# remaining share of the budget, tracked with a Stopwatch; a phase that runs
# over it is killed by its *process tree* (`taskkill /T /F`, not
# Stop-Process, which would leave MSBuild/VBCSCompiler children running --
# dotnet's build-server processes do not die with their parent). On a
# timeout this prints BUILD_TIMEOUT_MARKER and exits BUILD_TIMEOUT_EXIT_CODE,
# a sentinel distinct from any real dotnet/MSBuild exit code, so run.sh's
# build_timed_out can tell "the build timed out" apart from "the build
# failed". -WindowStyle Hidden, not -NoNewWindow: this runs over a plain SSH
# command, not inside the Desktop session, but Hidden is the deliberate
# choice either way -- the whole point of ticket #50 is that a build must
# never show anything on, or otherwise disturb, the Desktop session another
# run's Click test may be using at the same moment.
Set-Location '{{REMOTE_DIR}}'

$timeoutSeconds = {{BUILD_TIMEOUT_SECONDS}}
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

function Invoke-TimedStep {
  param(
    [string]$Exe,
    [string[]]$ExeArgs,
    [double]$RemainingSeconds,
    [string]$OutLog,
    [string]$ErrLog
  )
  $proc = Start-Process -FilePath $Exe -ArgumentList $ExeArgs -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput $OutLog -RedirectStandardError $ErrLog
  $waitMs = [int]([Math]::Max(0, $RemainingSeconds) * 1000)
  $exited = $proc.WaitForExit($waitMs)
  if (-not $exited) {
    & taskkill /T /F /PID $proc.Id | Out-Null
    return $null
  }
  return $proc.ExitCode
}

function Write-StepLog {
  param([string]$OutLog, [string]$ErrLog)
  if (Test-Path $OutLog) { Get-Content $OutLog }
  if (Test-Path $ErrLog) { Get-Content $ErrLog }
}

$restoreOut = Join-Path '{{REMOTE_DIR}}' 'restore-output.log'
$restoreErr = Join-Path '{{REMOTE_DIR}}' 'restore-error.log'
$remaining = $timeoutSeconds - $stopwatch.Elapsed.TotalSeconds
$restoreExit = Invoke-TimedStep -Exe 'dotnet' -ExeArgs @('restore', '{{SLN_NAME}}') `
  -RemainingSeconds $remaining -OutLog $restoreOut -ErrLog $restoreErr
Write-StepLog -OutLog $restoreOut -ErrLog $restoreErr
if ($null -eq $restoreExit) {
  Write-Output '{{BUILD_TIMEOUT_MARKER}}'
  exit {{BUILD_TIMEOUT_EXIT_CODE}}
}
if ($restoreExit -ne 0) { exit $restoreExit }

$buildOut = Join-Path '{{REMOTE_DIR}}' 'build-step-output.log'
$buildErr = Join-Path '{{REMOTE_DIR}}' 'build-step-error.log'
$remaining = $timeoutSeconds - $stopwatch.Elapsed.TotalSeconds
$buildExit = Invoke-TimedStep -Exe 'dotnet' -ExeArgs @('build', '{{SLN_NAME}}', '--configuration', 'Release', '--no-restore') `
  -RemainingSeconds $remaining -OutLog $buildOut -ErrLog $buildErr
Write-StepLog -OutLog $buildOut -ErrLog $buildErr
if ($null -eq $buildExit) {
  Write-Output '{{BUILD_TIMEOUT_MARKER}}'
  exit {{BUILD_TIMEOUT_EXIT_CODE}}
}
exit $buildExit
