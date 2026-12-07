# The engine of the Run command, on the machine that runs the Click tests.
#   Clicktest.ps1 check [-Target <address>]
#   Clicktest.ps1 run -SourceDir <folder> [-Target <address>] [-Timeout <seconds>]
#                 [-Wait <minutes>] [-RunId <id>] [-Caller <user@host>]
#   Clicktest.ps1 restore [-Target <address>] [-Force]
#                 0 ready, 6 a live lock, 10 not ready: the client reboots
#   Clicktest.ps1 stop -RunId <id>     ends an interrupted run on this machine
#   Clicktest.ps1 set-resolution [-Width <w>] [-Height <h>] [-WorkDir <folder>]
#   Clicktest.ps1 explore -Action <start|stop|screenshot|tree|act> -ExploreDir <folder>
#                 start: -SourceDir <folder> -Database <path> [-Today <date>]
#                 act: -AutomationId <id> -ElementAction <click|type|read> [-Text b64:<text>]
# The bash `clicktest` calls it, directly for local and over SSH for ssh://.
# -Target only names the Target in messages. Exit codes: see Run.ps1.
param(
    [Parameter(Position = 0)] [string] $Command = '',
    [string] $SourceDir = '',
    [string] $Target = 'local',
    [string] $Timeout = '',
    [string] $Wait = '',
    [string] $RunId = '',
    [string] $Caller = '',
    [int] $Width = 1280,
    [int] $Height = 1024,
    [string] $WorkDir = '',
    [switch] $Force,
    [string] $Action = '',
    [string] $ExploreDir = '',
    [string] $Database = '',
    [string] $Today = '',
    [string] $AutomationId = '',
    [string] $ElementAction = '',
    [string] $Text = ''
)
$ErrorActionPreference = 'Continue'
foreach ($part in 'Config', 'Readiness', 'Desktop', 'Lock', 'Run', 'Restore', 'Explore') { . (Join-Path $PSScriptRoot "$part.ps1") }

switch ($Command) {
    'check' {
        $code = Invoke-ClicktestCheck -Target $Target
    }
    'run' {
        if (-not $SourceDir -or -not (Test-Path -LiteralPath $SourceDir)) {
            [Console]::Error.WriteLine("Clicktest.ps1 run needs -SourceDir, an existing folder (got '$SourceDir').")
            exit 5
        }
        $code = Invoke-ClicktestRun -SourceDir $SourceDir -Target $Target -Timeout $Timeout -Wait $Wait -RunId $RunId -Caller $Caller
    }
    'stop' {
        if (-not $RunId) {
            [Console]::Error.WriteLine('Clicktest.ps1 stop needs -RunId.')
            exit 5
        }
        Stop-Run -Root 'C:/clicktest' -RunId $RunId
        $code = 0
    }
    'restore' {
        $code = Invoke-ClicktestRestore -Target $Target -Force $Force.IsPresent
    }
    'set-resolution' {
        $code = Invoke-ClicktestSetResolution -Width $Width -Height $Height -WorkDir $WorkDir
    }
    'explore' {
        $code = Invoke-ClicktestExplore -Action $Action -ExploreDir $ExploreDir -SourceDir $SourceDir -Target $Target `
            -Database $Database -Today $Today -AutomationId $AutomationId -ElementAction $ElementAction -Text $Text
    }
    default {
        [Console]::Error.WriteLine("Unknown command '$Command'. Usage: Clicktest.ps1 <check|run|restore|stop|set-resolution|explore> -SourceDir <folder> [-Timeout <seconds>] [-Wait <minutes>]")
        exit 5
    }
}
exit ([int]@($code)[-1])
