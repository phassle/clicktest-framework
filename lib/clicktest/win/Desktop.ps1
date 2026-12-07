# Runs a step with a time limit: a list of commands, or a screenshot. The
# one place that knows about scheduled tasks. A process in session 0 (an SSH
# shell) cannot reach the Desktop session, so a step that needs it goes
# through a task created with /it for the logged-on user.
#
# Dot-source this file for its functions. Run with -RunnerJob <file>, it is
# the runner: it runs that job where it was started, writing its pid first
# and the exit code last. The caller waits for the exit code file.
param([string] $RunnerJob = '')

$script:DesktopScript = $MyInvocation.MyCommand.Path

function Get-DesktopRoute {
    param([int] $SessionId)
    if ($SessionId -eq 0) { 'Task' } else { 'Direct' }
}

function Save-Screenshot {
    param([string] $Path)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
        $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}

# Sets the screen size of this session. CDS_UPDATEREGISTRY (1) keeps it for
# the console session. Only the width and height fields are set; the sizes
# come from GetSystemMetrics, as EnumDisplaySettings fails in a task's session.
function Set-DisplaySize {
    param([int] $Width, [int] $Height)
    Add-Type @'
using System; using System.Runtime.InteropServices;
public static class ClicktestDisplay {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight; }
  [DllImport("user32.dll")] public static extern int ChangeDisplaySettings(ref DEVMODE dm, int f);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
  public static string Size() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
}
'@
    $mode = New-Object ClicktestDisplay+DEVMODE
    $mode.dmSize = [Runtime.InteropServices.Marshal]::SizeOf($mode)
    $before = [ClicktestDisplay]::Size()
    $mode.dmPelsWidth = $Width
    $mode.dmPelsHeight = $Height
    $mode.dmFields = 0x80000 -bor 0x100000
    $code = [ClicktestDisplay]::ChangeDisplaySettings([ref]$mode, 1)
    "before=$before after=$([ClicktestDisplay]::Size()) code=$code"
}

function Test-DisplayResult {
    param([string] $Text, [int] $Width, [int] $Height)
    $Text -match "after=${Width}x${Height} code=0"
}

# Runs one job. Commands run in turn, stopping at the first that fails; the
# exit code is 'none' when one could not start: no exit code is not a failed
# test. A Function job dot-sources Script and calls Function with Arguments:
# exit code 0 with its output in OutputLog, or 1 with the error message.
function Invoke-RunnerJob {
    param([string] $Path)
    $job = Import-Clixml -LiteralPath $Path
    Set-Content -LiteralPath $job.PidFile -Value $PID -NoNewline
    $ErrorActionPreference = 'Continue'
    $code = 'none'
    try {
        if ($job.Screenshot) {
            Save-Screenshot -Path $job.Screenshot
            $code = 0
        } elseif ($job.Function) {
            $code = 1
            $ErrorActionPreference = 'Stop'
            . $job.Script
            $arguments = $job.Arguments
            $output = & $job.Function @arguments
            @($output) -join "`n" | Out-File -LiteralPath $job.OutputLog -Encoding utf8 -NoNewline
            $code = 0
        } else {
            foreach ($name in $job.Environment.Keys) { Set-Item -Path "env:$name" -Value $job.Environment[$name] }
            Set-Location -LiteralPath $job.WorkingDirectory
            foreach ($command in $job.Commands) {
                if (-not (Get-Command $command[0] -ErrorAction SilentlyContinue)) { throw "'$($command[0])' was not found." }
                $arguments = @($command | Select-Object -Skip 1)
                & $command[0] @arguments 2>&1 | ForEach-Object { "$_" } | Out-File -LiteralPath $job.OutputLog -Append -Encoding utf8
                $code = $LASTEXITCODE
                if ($code -ne 0) { break }
            }
        }
    } catch {
        if ($job.Function) {
            $_.Exception.Message | Out-File -LiteralPath $job.OutputLog -Encoding utf8 -NoNewline
        } else {
            $code = 'none'
            if ($job.OutputLog) {
                "Could not run the step: $($_.Exception.Message)" | Out-File -LiteralPath $job.OutputLog -Append -Encoding utf8
            }
        }
    }
    # Written aside and renamed, so the caller never reads a half-written file.
    Set-Content -LiteralPath "$($job.ExitFile).tmp" -Value $code -NoNewline
    Move-Item -LiteralPath "$($job.ExitFile).tmp" -Destination $job.ExitFile -Force
}

function Read-StepPid {
    param([string] $PidFile)
    $text = "$(Get-Content -LiteralPath $PidFile -ErrorAction SilentlyContinue)".Trim()
    if ($text -match '^\d+$') { [int]$text } else { $null }
}

function Stop-ProcessTree {
    param([int] $Id)
    if ($env:OS -eq 'Windows_NT') { cmd /c "taskkill /PID $Id /T /F >nul 2>&1" }
    else { Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue }
}

function Remove-DesktopTask {
    param([string] $TaskName)
    if (-not (Get-Command schtasks.exe -ErrorAction SilentlyContinue)) { return }
    # Through cmd: a missing task writes to stderr, which 5.1 turns into an
    # error under ErrorActionPreference Stop.
    cmd /c "schtasks /end /tn $TaskName >nul 2>&1"
    cmd /c "schtasks /delete /tn $TaskName /f >nul 2>&1"
}

# Returns $false when the runner could not be started.
function Start-Runner {
    param([string] $JobFile, [string] $Route, [string] $TaskName, [string] $WorkDir)
    if ($Route -eq 'Task') {
        # schtasks /tr takes at most 261 characters, and the source folder
        # can be long: the runner is copied beside the job.
        $runner = Join-Path $WorkDir 'desktop.ps1'
        Copy-Item -LiteralPath $script:DesktopScript -Destination $runner -Force
        $command = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $runner -RunnerJob $JobFile"
        # No /ru or /rl: the task runs unelevated as this user. /st is never
        # reached: the task is started with /run.
        & schtasks.exe /create /tn $TaskName /tr $command /sc once /st 23:59 /it /f 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { return $false }
        & schtasks.exe /run /tn $TaskName 2>&1 | Out-Null
        return ($LASTEXITCODE -eq 0)
    }
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = (Get-Process -Id $PID).Path
    $start.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script:DesktopScript`" -RunnerJob `"$JobFile`""
    $start.UseShellExecute = $false
    $null = [System.Diagnostics.Process]::Start($start)
    $true
}

# Runs Job and waits up to TimeoutSeconds. Returns TimedOut, and ExitText:
# the exit code as text, or $null when the step ended without one. On a
# timeout it takes ScreenshotOnTimeout first, then kills the step's tree.
function Invoke-Step {
    param(
        [Parameter(Mandatory = $true)] [string] $WorkDir,
        [Parameter(Mandatory = $true)] [string] $Name,
        [Parameter(Mandatory = $true)] [hashtable] $Job,
        [Parameter(Mandatory = $true)] [int] $TimeoutSeconds,
        [string] $Route = 'Direct',
        [string] $TaskName = "clicktest-$Name",
        [string] $ScreenshotOnTimeout = ''
    )
    $Job.PidFile = Join-Path $WorkDir "$Name.pid"
    $Job.ExitFile = Join-Path $WorkDir "$Name.exit"
    $jobFile = Join-Path $WorkDir "$Name.xml"
    # A step of the same name may have run here before (explore acts many
    # times): its exit file would end this wait at once.
    Remove-Item -LiteralPath $Job.ExitFile -Force -ErrorAction SilentlyContinue
    $Job | Export-Clixml -LiteralPath $jobFile
    try {
        if (-not (Start-Runner -JobFile $jobFile -Route $Route -TaskName $TaskName -WorkDir $WorkDir)) {
            return [PSCustomObject]@{ TimedOut = $false; ExitText = $null }
        }
        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
        while ([DateTime]::UtcNow -lt $deadline) {
            $ended = $false
            if (-not (Test-Path -LiteralPath $Job.ExitFile)) {
                $stepPid = Read-StepPid -PidFile $Job.PidFile
                $ended = $stepPid -and -not (Get-Process -Id $stepPid -ErrorAction SilentlyContinue)
            }
            if ($ended -or (Test-Path -LiteralPath $Job.ExitFile)) {
                $exitText = $null
                if (Test-Path -LiteralPath $Job.ExitFile) { $exitText = "$(Get-Content -LiteralPath $Job.ExitFile -Raw)".Trim() }
                return [PSCustomObject]@{ TimedOut = $false; ExitText = $exitText }
            }
            Start-Sleep -Milliseconds 500
        }
        if ($ScreenshotOnTimeout) {
            $shot = @{ Screenshot = $ScreenshotOnTimeout }
            $null = Invoke-Step -WorkDir $WorkDir -Name "$Name-shot" -Job $shot -TimeoutSeconds 30 -Route $Route -TaskName "$TaskName-shot"
        }
        [PSCustomObject]@{ TimedOut = $true; ExitText = $null }
    } finally {
        # Whatever ended the wait (a timeout, Ctrl-C), no step outlives it.
        # The pid file goes too, so a reused pid is never killed later.
        if (-not (Test-Path -LiteralPath $Job.ExitFile)) {
            $stepPid = Read-StepPid -PidFile $Job.PidFile
            if ($stepPid) { Stop-ProcessTree -Id $stepPid }
        }
        if ($Route -eq 'Task') { Remove-DesktopTask -TaskName $TaskName }
        Remove-Item -LiteralPath $Job.PidFile -Force -ErrorAction SilentlyContinue
    }
}

# Calls Function from Script in the Desktop session, by the route this
# process's session needs. Returns Ok, TimedOut and Output: the function's
# output, or its error message.
function Invoke-InDesktopSession {
    param(
        [Parameter(Mandatory = $true)] [string] $WorkDir,
        [Parameter(Mandatory = $true)] [string] $Name,
        [Parameter(Mandatory = $true)] [string] $Script,
        [Parameter(Mandatory = $true)] [string] $Function,
        [hashtable] $Arguments = @{},
        [int] $TimeoutSeconds = 40,
        [string] $TaskName = "clicktest-$Name",
        [string] $Route = ''
    )
    if (-not $Route) { $Route = Get-DesktopRoute -SessionId (Get-Process -Id $PID).SessionId }
    $log = Join-Path $WorkDir "$Name.out"
    Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
    $job = @{ Script = $Script; Function = $Function; Arguments = $Arguments; OutputLog = $log }
    $step = Invoke-Step -WorkDir $WorkDir -Name $Name -Job $job -TimeoutSeconds $TimeoutSeconds -Route $Route -TaskName $TaskName
    $output = ''
    if (Test-Path -LiteralPath $log) { $output = "$(Get-Content -LiteralPath $log -Raw)".Trim() }
    if ($step.TimedOut) { $output = "Timed out after ${TimeoutSeconds}s waiting for the Desktop session." }
    [PSCustomObject]@{ Ok = ((-not $step.TimedOut) -and $step.ExitText -eq '0'); TimedOut = $step.TimedOut; Output = $output }
}

# Sets the Desktop session's screen size and prints before, after and the
# ChangeDisplaySettings code. Returns 0 when the size is now the one asked for.
function Invoke-ClicktestSetResolution {
    param([int] $Width, [int] $Height, [string] $WorkDir = '')
    if (-not $WorkDir) { $WorkDir = Join-Path ([IO.Path]::GetTempPath()) "clicktest-set-resolution-$PID" }
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
    try {
        $result = Invoke-InDesktopSession -WorkDir $WorkDir -Name 'set-resolution' -Script $script:DesktopScript `
            -Function 'Set-DisplaySize' -Arguments @{ Width = $Width; Height = $Height }
        Write-Host $result.Output
        if ($result.Ok -and (Test-DisplayResult -Text $result.Output -Width $Width -Height $Height)) { return 0 }
        [Console]::Error.WriteLine("The screen size is not ${Width}x${Height}.")
        return 1
    } finally {
        Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($RunnerJob) { Invoke-RunnerJob -Path $RunnerJob }
