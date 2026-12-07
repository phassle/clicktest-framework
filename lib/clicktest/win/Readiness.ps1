# The Readiness check: gather the facts on this machine, then judge them.

$script:MinimumWidth = 1024
$script:MinimumHeight = 768

# Ready when a Desktop session is active (console or Remote Desktop), the
# resolution is at least 1024x768, and .NET and git are installed.
function Get-ReadinessVerdict {
    param([Parameter(Mandatory = $true)] $Facts)
    $reasons = @()
    if ($Facts.SessionState -eq 'Unknown') {
        $reasons += 'Could not read the Desktop session state (quser failed).'
    } elseif ($Facts.SessionState -ne 'Active') {
        $reasons += "The Desktop session is disconnected (state: $($Facts.SessionState)). Reconnect it, then run 'clicktest check' again."
    }
    if ($Facts.Width -lt $script:MinimumWidth -or $Facts.Height -lt $script:MinimumHeight) {
        $reasons += "Screen resolution $($Facts.Width)x$($Facts.Height) is below the minimum $($script:MinimumWidth)x$($script:MinimumHeight)."
    }
    if (-not $Facts.DotNetVersion) { $reasons += '.NET is not installed.' }
    if (-not $Facts.GitVersion) { $reasons += 'git is not installed.' }
    [PSCustomObject]@{
        Ready        = ($reasons.Count -eq 0)
        Disconnected = ($Facts.SessionState -eq 'Disconnected')
        Resolution   = "$($Facts.Width)x$($Facts.Height)"
        Reasons      = $reasons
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
    [PSCustomObject]@{
        SessionState  = $sessionState
        Width         = [int]$video.CurrentHorizontalResolution
        Height        = [int]$video.CurrentVerticalResolution
        DotNetVersion = Get-VersionLine 'dotnet'
        GitVersion    = Get-VersionLine 'git'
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
    if ($Verdict.Disconnected -and $Target -like 'ssh://*') {
        $lines += "Restore the Desktop session with: clicktest restore --target $Target"
    }
    $lines
}
