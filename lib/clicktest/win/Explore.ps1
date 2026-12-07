# `clicktest explore`: start the app with a given start state, screenshot
# its window, dump its UI Automation tree and act on one element, so an
# agent can learn the app before it writes a Click test.
#
# Everything that touches the window runs in the Desktop session through
# Invoke-InDesktopSession (Desktop.ps1), which dot-sources this file there.
# Needs Config.ps1, Desktop.ps1 and Run.ps1 dot-sourced for
# Invoke-ClicktestExplore; the UI Automation functions need nothing else.
# See docs/adr/0009-click-test-pattern-and-explore-scripts.md.

$script:ExploreScript = $MyInvocation.MyCommand.Path

# --- Pure parts

function Test-ExploreAction {
    param([string] $Action)
    @('click', 'type', 'read') -contains $Action
}

function Get-ExploreAppArguments {
    param([string] $DatabasePath, [string] $Today = '')
    $text = "--database `"$DatabasePath`""
    if ($Today) { $text += " --today $Today" }
    $text
}

# Text travels as b64:<base64 of UTF-8>: Windows PowerShell 5.1 drops an
# empty argument to a native command, and quotes would need escaping twice.
function ConvertFrom-ExploreText {
    param([string] $Text)
    if ($Text -like 'b64:*') { return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Text.Substring(4))) }
    $Text
}

function Format-TreeLine {
    param([int] $Depth, $ControlType, $Name, $AutomationId, $Enabled, $Bounds)
    "$(' ' * ($Depth * 2))$ControlType Name=`"$Name`" AutomationId=`"$AutomationId`" Enabled=$Enabled Bounds=$Bounds"
}

# --- UI Automation, in the Desktop session

function Initialize-UIAutomation {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
}

# The window among the desktop's top-level windows, by process id.
# Process.MainWindowHandle stays zero for a window opened from a scheduled
# task, so it cannot be used.
function Find-AppWindow {
    param([int] $ProcessId)
    Initialize-UIAutomation
    $condition = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $ProcessId)
    [System.Windows.Automation.AutomationElement]::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Children, $condition)
}

function Get-AppWindow {
    param([string] $PidFile)
    $appPid = [int](Get-Content -LiteralPath $PidFile)
    $window = Find-AppWindow -ProcessId $appPid
    if ($null -eq $window) { throw "No window found for process id $appPid. Has the app been started with 'explore start'?" }
    $window
}

# Starts the app, writes its pid, and waits up to 30s for its window.
function Start-ExploreApp {
    param([string] $ExePath, [string] $AppArguments, [string] $WorkingDirectory, [string] $PidFile)
    $process = Start-Process -FilePath $ExePath -ArgumentList $AppArguments -WorkingDirectory $WorkingDirectory -PassThru
    Set-Content -LiteralPath $PidFile -Value $process.Id -NoNewline
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $deadline) {
        if ($null -ne (Find-AppWindow -ProcessId $process.Id)) { return $process.Id }
        Start-Sleep -Milliseconds 300
    }
    throw "The app's window did not appear within 30s of starting process $($process.Id)."
}

# PrintWindow with PW_RENDERFULLCONTENT (2) draws the window's real content
# even when another window covers it; raising the window first is not
# reliable, as focus-stealing prevention can refuse it.
function Save-WindowShot {
    param([string] $PidFile, [string] $Path)
    $window = Get-AppWindow -PidFile $PidFile
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class ClicktestWindowShot {
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
  struct RECT { public int Left, Top, Right, Bottom; }
  public static Bitmap Capture(IntPtr hWnd) {
    RECT r; GetWindowRect(hWnd, out r);
    var bitmap = new Bitmap(r.Right - r.Left, r.Bottom - r.Top);
    using (var g = Graphics.FromImage(bitmap)) { var dc = g.GetHdc(); PrintWindow(hWnd, dc, 2); g.ReleaseHdc(dc); }
    return bitmap;
  }
}
'@
    $bitmap = [ClicktestWindowShot]::Capture([IntPtr]$window.Current.NativeWindowHandle)
    try { $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png) } finally { $bitmap.Dispose() }
    $Path
}

# Each property is read on its own, so one element refusing one property
# does not blank the rest of the tree.
function Write-ElementTree {
    param([string] $PidFile, [string] $Path)
    $window = Get-AppWindow -PidFile $PidFile
    $writer = New-Object System.IO.StreamWriter($Path)
    try { Write-ElementNode -Element $window -Depth 0 -Writer $writer } finally { $writer.Close() }
    $Path
}

function Write-ElementNode {
    param($Element, [int] $Depth, $Writer)
    $values = @{}
    foreach ($property in 'ControlType', 'Name', 'AutomationId', 'IsEnabled', 'BoundingRectangle') {
        try { $values[$property] = $Element.Current.$property } catch { $values[$property] = "<unavailable: $($_.Exception.Message)>" }
    }
    $type = $values.ControlType
    if ($type -is [System.Windows.Automation.ControlType]) { $type = $type.ProgrammaticName }
    $Writer.WriteLine((Format-TreeLine -Depth $Depth -ControlType $type -Name $values.Name -AutomationId $values.AutomationId `
                -Enabled $values.IsEnabled -Bounds $values.BoundingRectangle))
    try {
        $children = $Element.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    } catch {
        $Writer.WriteLine("$(' ' * ($Depth * 2))  <could not enumerate children: $($_.Exception.Message)>")
        return
    }
    foreach ($child in $children) { Write-ElementNode -Element $child -Depth ($Depth + 1) -Writer $Writer }
}

# Acts through UI Automation patterns, like a page object: they reach the
# control even when the window is covered. Never simulated mouse or keys.
function Invoke-ElementAction {
    param([string] $PidFile, [string] $AutomationId, [string] $Action, [string] $Text = '')
    $window = Get-AppWindow -PidFile $PidFile
    $condition = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::AutomationIdProperty, $AutomationId)
    $element = $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $condition)
    if ($null -eq $element) { throw "No element with AutomationId '$AutomationId' was found in the app's window." }
    switch ($Action) {
        'click' {
            $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
            return 'OK'
        }
        'type' {
            $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue((ConvertFrom-ExploreText $Text))
            return 'OK'
        }
        'read' {
            # No ValuePattern (a label or a button): the displayed text.
            try { return $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }
            catch { return $element.Current.Name }
        }
    }
    throw "Unknown action '$Action'. Use click, type or read."
}

# --- The command, beside the Desktop session

# ExploreDir is the session's folder: app.pid, explore.db and the outputs.
# SourceDir (start only) is what is built and run: the checkout locally, the
# sent working tree (the same folder as ExploreDir) on an ssh:// Target.
# Returns the exit code: 0, 1 an action failed, 2 build failed, 3 the app
# did not start, 5 a wrong call.
function Invoke-ClicktestExplore {
    param(
        [string] $Action, [string] $ExploreDir, [string] $SourceDir = '', [string] $Target = 'local',
        [string] $Database = '', [string] $Today = '',
        [string] $AutomationId = '', [string] $ElementAction = '', [string] $Text = ''
    )
    if (-not $ExploreDir) { Write-Problem 'explore needs -ExploreDir.'; return 5 }
    $pidFile = Join-Path $ExploreDir 'app.pid'
    $taskPrefix = "clicktest-$(Split-Path -Leaf $ExploreDir)"
    switch ($Action) {
        'start' { return (Start-ExploreSession -ExploreDir $ExploreDir -SourceDir $SourceDir -Target $Target -Database $Database -Today $Today) }
        'stop' {
            $appPid = Read-StepPid -PidFile $pidFile
            if ($appPid) { Stop-ProcessTree -Id $appPid }
            Remove-ExploreDir -Path $ExploreDir
            return 0
        }
        'screenshot' { $result = Invoke-InDesktopSession -WorkDir $ExploreDir -Name 'screenshot' -TaskName "$taskPrefix-screenshot" -Script $script:ExploreScript `
                -Function 'Save-WindowShot' -Arguments @{ PidFile = $pidFile; Path = (Join-Path $ExploreDir 'screenshot.png') } }
        'tree' { $result = Invoke-InDesktopSession -WorkDir $ExploreDir -Name 'tree' -TaskName "$taskPrefix-tree" -Script $script:ExploreScript `
                -Function 'Write-ElementTree' -Arguments @{ PidFile = $pidFile; Path = (Join-Path $ExploreDir 'tree.txt') } }
        'act' {
            if (-not $AutomationId) { Write-Problem 'An AutomationId is required.'; return 5 }
            if (-not (Test-ExploreAction $ElementAction)) { Write-Problem "Malformed action: '$ElementAction'. Use click, type or read."; return 5 }
            $result = Invoke-InDesktopSession -WorkDir $ExploreDir -Name 'act' -TaskName "$taskPrefix-act" -Script $script:ExploreScript `
                -Function 'Invoke-ElementAction' -Arguments @{ PidFile = $pidFile; AutomationId = $AutomationId; Action = $ElementAction; Text = $Text }
        }
        default { Write-Problem "Unknown explore action '$Action'. Use start, stop, screenshot, tree or act."; return 5 }
    }
    if (-not $result.Ok) { Write-Problem "The action failed: $($result.Output)"; return 1 }
    [Console]::Out.WriteLine($result.Output)
    0
}

function Start-ExploreSession {
    param([string] $ExploreDir, [string] $SourceDir, [string] $Target, [string] $Database, [string] $Today)
    $config = Get-ClicktestConfig -SourceDir $SourceDir
    if (-not $config['CLICKTEST_SOLUTION'] -or -not $config['CLICKTEST_APP_EXE']) {
        Write-Problem 'clicktest.config must name CLICKTEST_SOLUTION and CLICKTEST_APP_EXE (or set them in the environment).'
        return 5
    }
    $databasePath = Join-Path $SourceDir $Database
    if (-not $Database -or -not (Test-Path -LiteralPath $databasePath -PathType Leaf)) {
        Write-Problem "The database '$Database' was not found in $SourceDir."
        return 5
    }
    New-Item -ItemType Directory -Force -Path $ExploreDir | Out-Null
    $buildLog = Join-Path $ExploreDir 'build-output.log'
    $solution = $config['CLICKTEST_SOLUTION']
    $build = Invoke-Step -WorkDir $ExploreDir -Name 'build' -TimeoutSeconds 600 -Route 'Direct' -Job @{
        Commands         = @(@('dotnet', 'restore', $solution), @('dotnet', 'build', $solution, '--configuration', 'Release', '--no-restore'))
        Environment      = @{}
        WorkingDirectory = $SourceDir
        OutputLog        = $buildLog
    }
    if ($build.TimedOut -or $build.ExitText -ne '0') {
        Write-Problem (@("Build failed. See $buildLog. Its end:") + @(Get-Content -LiteralPath $buildLog -Tail 20 -ErrorAction SilentlyContinue))
        return 2
    }
    $copy = Join-Path $ExploreDir 'explore.db'
    Copy-Item -LiteralPath $databasePath -Destination $copy -Force
    $launch = Invoke-InDesktopSession -WorkDir $ExploreDir -Name 'launch' -TaskName "clicktest-$(Split-Path -Leaf $ExploreDir)-launch" `
        -Script $script:ExploreScript -Function 'Start-ExploreApp' -Arguments @{
        ExePath = (Join-Path $SourceDir $config['CLICKTEST_APP_EXE']); WorkingDirectory = $ExploreDir
        AppArguments = (Get-ExploreAppArguments -DatabasePath $copy -Today $Today); PidFile = (Join-Path $ExploreDir 'app.pid')
    }
    if (-not $launch.Ok) {
        Write-Problem "The app did not start: $($launch.Output)"
        $appPid = Read-StepPid -PidFile (Join-Path $ExploreDir 'app.pid')
        if ($appPid) { Stop-ProcessTree -Id $appPid }
        return 3
    }
    [Console]::Out.WriteLine("Started: process $($launch.Output) on '$Target', working directory $ExploreDir.")
    0
}

# A just-killed app can hold its files for a moment.
function Remove-ExploreDir {
    param([string] $Path)
    for ($try = 0; $try -lt 15 -and (Test-Path -LiteralPath $Path); $try++) {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $Path) { Start-Sleep -Seconds 1 }
    }
}
