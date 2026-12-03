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
# for what was measured, including a first implementation's own bug). Each
# phase (restore, then build) gets its own remaining share of the budget,
# tracked with a Stopwatch; a phase that runs over it is killed by its
# *process tree* (`taskkill /T /F`, not Stop-Process, which would leave
# MSBuild/VBCSCompiler children running -- dotnet's build-server processes do
# not die with their parent). On a timeout this prints BUILD_TIMEOUT_MARKER
# and exits BUILD_TIMEOUT_EXIT_CODE, a sentinel distinct from any real
# dotnet/MSBuild exit code, so run.sh's build_timed_out can tell "the build
# timed out" apart from "the build failed".
#
# Invoke-TimedStep starts each phase with the raw .NET
# [System.Diagnostics.Process]::Start(), not the Start-Process *cmdlet* --
# measured live against the real Target: Start-Process -PassThru combined
# with -RedirectStandardOutput/-RedirectStandardError returned a Process
# object whose .ExitCode came back empty even once the process had plainly
# finished (confirmed by -HasExited and by its full output already sitting in
# the redirected file), which made every build -- including a fast,
# successful one -- look like a timeout. cmd.exe is used only to perform the
# output/error redirection to a file at the shell level (`> file 2>&1`), so
# PowerShell's own stream-redirection plumbing is not involved at all; the
# raw Process object this returns reports both HasExited and ExitCode
# correctly. No window ever appears either way (CreateNoWindow): the whole
# point of ticket #50 is that a build must never show anything on, or
# otherwise disturb, the Desktop session another run's Click test may be
# using at the same moment.
Set-Location '{{REMOTE_DIR}}'

$timeoutSeconds = {{BUILD_TIMEOUT_SECONDS}}
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

function Invoke-TimedStep {
  param(
    [string]$CommandLine,
    [double]$RemainingSeconds,
    [string]$OutLog
  )
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'cmd.exe'
  $psi.Arguments = "/c $CommandLine > `"$OutLog`" 2>&1"
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  # Set-Location above only moves *PowerShell's own* current location; a
  # process started directly via [System.Diagnostics.Process]::Start (as
  # opposed to the Start-Process cmdlet, which is PowerShell-aware) inherits
  # [Environment]::CurrentDirectory instead, which Set-Location does not
  # change -- measured live against the real Target: that stayed the SSH
  # session's own home directory, so dotnet looked for '{{SLN_NAME}}' in the
  # wrong place. WorkingDirectory must be set explicitly.
  $psi.WorkingDirectory = '{{REMOTE_DIR}}'

  $proc = [System.Diagnostics.Process]::Start($psi)
  $waitMs = [int]([Math]::Max(0, $RemainingSeconds) * 1000)
  $exited = $proc.WaitForExit($waitMs)
  if (-not $exited) {
    & taskkill /T /F /PID $proc.Id | Out-Null
    return $null
  }
  return $proc.ExitCode
}

$restoreOut = Join-Path '{{REMOTE_DIR}}' 'restore-output.log'
$remaining = $timeoutSeconds - $stopwatch.Elapsed.TotalSeconds
$restoreExit = Invoke-TimedStep -CommandLine "dotnet restore `"{{SLN_NAME}}`"" `
  -RemainingSeconds $remaining -OutLog $restoreOut
if (Test-Path $restoreOut) { Get-Content $restoreOut }
if ($null -eq $restoreExit) {
  Write-Output '{{BUILD_TIMEOUT_MARKER}}'
  exit {{BUILD_TIMEOUT_EXIT_CODE}}
}
if ($restoreExit -ne 0) { exit $restoreExit }

$buildOut = Join-Path '{{REMOTE_DIR}}' 'build-step-output.log'
$remaining = $timeoutSeconds - $stopwatch.Elapsed.TotalSeconds
$buildExit = Invoke-TimedStep -CommandLine "dotnet build `"{{SLN_NAME}}`" --configuration Release --no-restore" `
  -RemainingSeconds $remaining -OutLog $buildOut
if (Test-Path $buildOut) { Get-Content $buildOut }
if ($null -eq $buildExit) {
  Write-Output '{{BUILD_TIMEOUT_MARKER}}'
  exit {{BUILD_TIMEOUT_EXIT_CODE}}
}
exit $buildExit
