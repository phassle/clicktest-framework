# The build step of `clicktest run` in ssh:// mode. run.sh fills in the
# placeholders and runs this on the Target as a plain SSH command: a build
# needs no Desktop session.
#
# Restore and build share one time limit. A step that runs over it is killed
# with its whole process tree, because dotnet's build servers outlive their
# parent. The script then prints the timeout marker and exits with the
# timeout exit code, so run.sh can tell a timeout from a failed build.
Set-Location '{{REMOTE_DIR}}'

$timeoutSeconds = {{BUILD_TIMEOUT_SECONDS}}
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# Invoke-TimedStep -CommandLine -RemainingSeconds -OutLog
# Runs CommandLine through cmd.exe with its output in OutLog. Returns the
# exit code, or $null when the step was killed for running over its time.
# Uses Process.Start, not Start-Process: with redirected output, the
# Start-Process cmdlet can return an empty ExitCode for a finished process.
# CreateNoWindow keeps the build off the Desktop session, where another
# run's Click test may be working.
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
  # Set-Location does not change the working directory of a process started
  # with Process.Start, so it is set here.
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
