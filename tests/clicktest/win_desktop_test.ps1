# Unit tests for lib/clicktest/win/Desktop.ps1: the route to the Desktop
# session, and running a step directly (the route that needs no scheduled
# task), with a PowerShell child as the step.
#   powershell -NoProfile -File tests/clicktest/win_desktop_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Desktop.ps1')

Assert-Eq 'Task' (Get-DesktopRoute -SessionId 0) 'session 0 (an SSH shell) goes through a scheduled task'
Assert-Eq 'Direct' (Get-DesktopRoute -SessionId 1) 'a process in the console session runs directly'
Assert-Eq 'Direct' (Get-DesktopRoute -SessionId 3) 'a process in a Remote Desktop session runs directly'

$shell = (Get-Process -Id $PID).Path
$work = New-TestFolder
try {
    $log = Join-Path $work 'out.log'
    $job = @{
        Commands         = @(, @($shell, '-NoProfile', '-Command', 'Write-Output (''evidence='' + $env:CLICKTEST_EVIDENCE_DIR); exit 3'))
        Environment      = @{ CLICKTEST_EVIDENCE_DIR = 'C:/somewhere' }
        WorkingDirectory = $work
        OutputLog        = $log
    }
    $result = Invoke-Step -WorkDir $work -Name 'one' -Job $job -TimeoutSeconds 60 -Route 'Direct'
    Assert-True (-not $result.TimedOut) 'a quick step does not time out'
    Assert-Eq '3' $result.ExitText 'the step''s exit code comes back'
    Assert-True ((Get-Content -LiteralPath $log -Raw) -like '*evidence=C:/somewhere*') 'the step sees its environment, and its output is logged'

    $job.Commands = @(@($shell, '-NoProfile', '-Command', 'Write-Output first'), @($shell, '-NoProfile', '-Command', 'Write-Output second; exit 0'))
    $job.OutputLog = Join-Path $work 'two.log'
    $result = Invoke-Step -WorkDir $work -Name 'two' -Job $job -TimeoutSeconds 60 -Route 'Direct'
    Assert-Eq '0' $result.ExitText 'commands run in turn'
    Assert-True ((Get-Content -LiteralPath $job.OutputLog -Raw) -like '*first*second*') 'every command''s output goes to one log'

    $job.Commands = @(@($shell, '-NoProfile', '-Command', 'exit 5'), @($shell, '-NoProfile', '-Command', 'Write-Output never'))
    $job.OutputLog = Join-Path $work 'three.log'
    $result = Invoke-Step -WorkDir $work -Name 'three' -Job $job -TimeoutSeconds 60 -Route 'Direct'
    Assert-Eq '5' $result.ExitText 'stops at the first command that fails'
    Assert-True (-not ((Get-Content -LiteralPath $job.OutputLog -Raw) -like '*never*')) 'the rest do not run'

    $job.Commands = @(, @('clicktest-no-such-program'))
    $job.OutputLog = Join-Path $work 'four.log'
    $result = Invoke-Step -WorkDir $work -Name 'four' -Job $job -TimeoutSeconds 60 -Route 'Direct'
    Assert-True ($result.ExitText -notmatch '^-?\d+$') "a program that cannot start gives no exit code (got '$($result.ExitText)')"
    Assert-True ((Get-Content -LiteralPath $job.OutputLog -Raw) -like '*clicktest-no-such-program*') 'the log says what could not start'

    if ($env:OS -eq 'Windows_NT') {
        $childPidFile = Join-Path $work 'child.pid'
        $job.Commands = @(, @($shell, '-NoProfile', '-Command', "Set-Content -LiteralPath $childPidFile -Value `$PID; Write-Output started; Start-Sleep -Seconds 120"))
        $job.OutputLog = Join-Path $work 'five.log'
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $result = Invoke-Step -WorkDir $work -Name 'five' -Job $job -TimeoutSeconds 3 -Route 'Direct'
        Assert-True $result.TimedOut 'a step that runs over its time times out'
        Assert-True ($watch.Elapsed.TotalSeconds -lt 30) 'the timeout does not wait for the step'
        $childPid = [int](Get-Content -LiteralPath $childPidFile)
        Start-Sleep -Seconds 1
        Assert-True ($null -eq (Get-Process -Id $childPid -ErrorAction SilentlyContinue)) 'the timed-out step is killed, with its children'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $work 'five.pid'))) 'its pid file is removed'
        Assert-True ((Get-Content -LiteralPath $job.OutputLog -Raw) -like '*started*') 'what the step wrote before the timeout is kept'
    }
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

# --- A function run in the Desktop session, as explore and set-resolution use
$work = New-TestFolder
try {
    $script = Join-Path $work 'helpers.ps1'
    Set-Content -LiteralPath $script -Value @(
        'function Get-Greeting { param([string] $Name) "hello $Name" }',
        'function Get-Failure { throw ''the window is gone'' }'
    )
    $result = Invoke-InDesktopSession -WorkDir $work -Name 'greet' -Script $script -Function 'Get-Greeting' -Arguments @{ Name = 'desk' } -Route 'Direct'
    Assert-True $result.Ok 'a function that returns is Ok'
    Assert-Eq 'hello desk' $result.Output 'its output comes back'

    $result = Invoke-InDesktopSession -WorkDir $work -Name 'fail' -Script $script -Function 'Get-Failure' -Arguments @{} -Route 'Direct'
    Assert-True (-not $result.Ok) 'a function that throws is not Ok'
    Assert-Eq 'the window is gone' $result.Output 'the error message comes back'

    $result = Invoke-InDesktopSession -WorkDir $work -Name 'greet' -Script $script -Function 'Get-Failure' -Arguments @{} -Route 'Direct'
    Assert-True (-not $result.Ok) 'a step run again under the same name reports its own result, not the last one'
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

Assert-True (Test-DisplayResult -Text 'before=1024x768 after=1280x1024 code=0' -Width 1280 -Height 1024) 'the size changed as asked'
Assert-True (-not (Test-DisplayResult -Text 'before=1024x768 after=1024x768 code=-2' -Width 1280 -Height 1024)) 'a refused change is a failure'
Assert-True (-not (Test-DisplayResult -Text '' -Width 1280 -Height 1024)) 'no result is a failure'

Complete-Tests
