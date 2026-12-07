# The Readiness check: gather the facts on this machine, then judge them.

$script:MinimumWidth = 1024
$script:MinimumHeight = 768

# Windows setup screens that cover the desktop, told apart by process facts.
# Click tests still pass under them (UI Automation reaches the window
# underneath), but every screenshot shows the screen instead of the app.
# WWAHost.exe -ServerName:App.wwa hosts "Choose privacy settings for your
# device" and the other first-logon setup screens.
$script:SetupScreenProcesses = @(
    @{ Name = 'WWAHost.exe'; Argument = '-ServerName:App\.wwa(\s|"|$)'; Label = 'WWAHost.exe -ServerName:App.wwa' }
)

# Ready when a Desktop session is active (console or Remote Desktop), the
# resolution is at least 1024x768, .NET and git are installed, and no setup
# screen covers the desktop. RebootHelps is set where a reason is made, for
# the one reason a reboot fixes: the Desktop session is not there, and
# auto-logon brings it back. No other reason goes away with a reboot.
function Get-ReadinessVerdict {
    param([Parameter(Mandatory = $true)] $Facts)
    $reasons = @()
    $rebootHelps = $false
    if ($Facts.SessionState -eq 'Unknown') {
        $reasons += 'Could not read the Desktop session state (quser failed).'
    } elseif ($Facts.SessionState -ne 'Active') {
        $reasons += "The Desktop session is disconnected (state: $($Facts.SessionState)). Reconnect it, then run 'clicktest check' again."
        $rebootHelps = $true
    }
    if ($Facts.Width -lt $script:MinimumWidth -or $Facts.Height -lt $script:MinimumHeight) {
        $reasons += "Screen resolution $($Facts.Width)x$($Facts.Height) is below the minimum $($script:MinimumWidth)x$($script:MinimumHeight). Set it with infra/azure/set-resolution.sh."
    }
    if (-not $Facts.DotNetVersion) { $reasons += '.NET is not installed. Install the .NET SDK (infra/azure/bootstrap.ps1 does).' }
    if (-not $Facts.GitVersion) { $reasons += 'git is not installed. Install git (infra/azure/bootstrap.ps1 does).' }
    foreach ($screen in @($Facts.SetupScreens | Where-Object { $_ })) {
        $reasons += "A Windows setup screen covers the desktop: $screen. Click tests pass under it, but every screenshot shows it. Click through it once on the desktop. To keep the privacy screen from coming back, set the policy DisablePrivacyExperience (infra/azure/bootstrap.ps1 sets it)."
    }
    [PSCustomObject]@{
        Ready       = ($reasons.Count -eq 0)
        RebootHelps = $rebootHelps
        Resolution  = "$($Facts.Width)x$($Facts.Height)"
        Reasons     = $reasons
    }
}

# quser prints a header, then one row per session with "Active" or "Disc".
function Get-SessionStateFromQuser {
    param([string[]] $Lines = @())
    foreach ($row in @($Lines | Select-Object -Skip 1)) {
        if ($row -match '\bActive\b') { return 'Active' }
    }
    'Disconnected'
}

# Processes are Win32_Process facts: Name, SessionId and CommandLine. Only a
# Desktop session (any session but 0) can show a screen, whichever session
# this check itself runs in. A command line that cannot be read is not
# counted.
function Find-SetupScreens {
    param([object[]] $Processes = @())
    foreach ($process in @($Processes | Where-Object { $_ })) {
        if ([int]$process.SessionId -eq 0 -or -not $process.CommandLine) { continue }
        foreach ($known in $script:SetupScreenProcesses) {
            if ($process.Name -eq $known.Name -and $process.CommandLine -match $known.Argument) {
                "$($known.Label) in session $($process.SessionId)"
            }
        }
    }
}

function Get-VersionLine {
    param([string] $Command)
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return $null }
    $output = @(& $Command --version 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $output) { return $null }
    "$($output[0])".Trim()
}

# A process already in a Desktop session (route Direct) is itself the proof
# that the desktop is there; quser is only asked from session 0. QuserLines
# is $null when quser is not installed.
function Get-SessionState {
    param([string] $Route, [AllowNull()] [string[]] $QuserLines)
    if ($Route -eq 'Direct') { return 'Active' }
    if ($null -eq $QuserLines) { return 'Unknown' }
    Get-SessionStateFromQuser -Lines $QuserLines
}

function Get-ReadinessFacts {
    $route = Get-DesktopRoute -SessionId (Get-Process -Id $PID).SessionId
    $quserLines = $null
    if ($route -eq 'Task' -and (Get-Command quser -ErrorAction SilentlyContinue)) {
        # quser exits 1 when there is no session at all.
        $quserLines = @(cmd /c 'quser 2>nul')
    }
    $sessionState = Get-SessionState -Route $route -QuserLines $quserLines
    # CIM needs no desktop handle, unlike System.Windows.Forms.
    $video = Get-CimInstance -ClassName Win32_VideoController | Select-Object -First 1
    $filter = ($script:SetupScreenProcesses | ForEach-Object { "Name = '$($_.Name)'" }) -join ' OR '
    $processes = @(Get-CimInstance -ClassName Win32_Process -Filter $filter)
    [PSCustomObject]@{
        SessionState  = $sessionState
        Width         = [int]$video.CurrentHorizontalResolution
        Height        = [int]$video.CurrentVerticalResolution
        DotNetVersion = Get-VersionLine 'dotnet'
        GitVersion    = Get-VersionLine 'git'
        SetupScreens  = @(Find-SetupScreens -Processes $processes)
    }
}

function Format-CheckReport {
    param([Parameter(Mandatory = $true)] $Verdict)
    $lines = @("Resolution: $($Verdict.Resolution)")
    if ($Verdict.Ready) { $lines += 'Target is ready.' }
    $lines
}

function Format-NotReadyText {
    param([Parameter(Mandatory = $true)] $Verdict, [string] $Target = 'local')
    $lines = @('Target is not ready:')
    foreach ($reason in $Verdict.Reasons) { $lines += "  - $reason" }
    if ($Verdict.RebootHelps -and $Target -like 'ssh://*') {
        $lines += "Restore the Desktop session with: clicktest restore --target $Target"
    }
    $lines
}
