# Unit tests for lib/clicktest/win/Explore.ps1: the parts that need no app
# window, and the calls explore refuses before it touches one.
#   powershell -NoProfile -File tests/clicktest/win_explore_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
foreach ($part in 'Config', 'Desktop', 'Run', 'Explore') { . (Join-Path $repoRoot "lib/clicktest/win/$part.ps1") }

function Invoke-Captured {
    param([scriptblock] $Block)
    $writer = New-Object System.IO.StringWriter
    $out = [Console]::Out
    $err = [Console]::Error
    [Console]::SetOut($writer)
    [Console]::SetError($writer)
    try { $result = & $Block } finally { [Console]::SetOut($out); [Console]::SetError($err) }
    [PSCustomObject]@{ Result = $result; Text = $writer.ToString() }
}

function ConvertTo-B64 { param([string] $Text) 'b64:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text)) }

# --- Pure parts
Assert-True (Test-ExploreAction 'click') 'click is an action'
Assert-True (Test-ExploreAction 'type') 'type is an action'
Assert-True (Test-ExploreAction 'read') 'read is an action'
Assert-True (-not (Test-ExploreAction 'drag')) 'drag is not'
Assert-True (-not (Test-ExploreAction '')) 'nothing is not'

Assert-Eq '--database "C:/x/explore.db"' (Get-ExploreAppArguments -DatabasePath 'C:/x/explore.db') 'the database alone'
Assert-Eq '--database "C:/x/explore.db" --today 2026-01-15' (Get-ExploreAppArguments -DatabasePath 'C:/x/explore.db' -Today '2026-01-15') 'with --today'

Assert-Eq '' (ConvertFrom-ExploreText 'b64:') 'empty text survives, so type can clear a field'
Assert-Eq "it's ""quoted""" (ConvertFrom-ExploreText (ConvertTo-B64 "it's ""quoted""")) 'quotes survive'
$name = "$([char]0xC5)sa $([char]0xD6)berg"
Assert-Eq $name (ConvertFrom-ExploreText (ConvertTo-B64 $name)) 'non-ASCII text survives'
Assert-Eq 'plain' (ConvertFrom-ExploreText 'plain') 'text without the prefix is taken as it is'

Assert-Eq '  ControlType.Edit Name="Search" AutomationId="SearchBox" Enabled=True Bounds=1,2,3,4' `
(Format-TreeLine -Depth 1 -ControlType 'ControlType.Edit' -Name 'Search' -AutomationId 'SearchBox' -Enabled $true -Bounds '1,2,3,4') 'a tree line, indented two spaces a level'

# --- Wrong calls
$work = New-TestFolder
try {
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'tree' -ExploreDir '' }
    Assert-Eq 5 $run.Result 'no explore folder is a wrong call'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'dance' -ExploreDir $work }
    Assert-Eq 5 $run.Result 'an unknown action is a wrong call'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'act' -ExploreDir $work -ElementAction 'click' }
    Assert-Eq 5 $run.Result 'act needs an AutomationId'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'act' -ExploreDir $work -AutomationId 'SearchBox' -ElementAction 'drag' }
    Assert-Eq 5 $run.Result 'act needs a known action'
    Assert-True ($run.Text -like "*Malformed action: 'drag'*") 'and says which'

    $source = Join-Path $work 'source'
    New-Item -ItemType Directory -Path $source | Out-Null
    $env:CLICKTEST_CONFIG = Join-Path $source 'clicktest.config'
    Set-Content -LiteralPath $env:CLICKTEST_CONFIG -Value 'CLICKTEST_SOLUTION=App.sln'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'start' -ExploreDir (Join-Path $work 'session') -SourceDir $source -Database 'app.db' }
    Assert-Eq 5 $run.Result 'start needs CLICKTEST_APP_EXE'
    Assert-True ($run.Text -like '*CLICKTEST_APP_EXE*') 'and says so'

    Add-Content -LiteralPath $env:CLICKTEST_CONFIG -Value 'CLICKTEST_APP_EXE=bin/App.exe'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'start' -ExploreDir (Join-Path $work 'session') -SourceDir $source -Database 'missing.db' }
    Assert-Eq 5 $run.Result 'a database that is not there is a wrong call'
    Assert-True ($run.Text -like "*'missing.db' was not found*") 'and says which'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $work 'session'))) 'nothing is created for a wrong call'

    # stop with no app left still removes the folder
    $session = Join-Path $work 'stopped'
    New-Item -ItemType Directory -Path $session | Out-Null
    Set-Content -LiteralPath (Join-Path $session 'app.pid') -Value '999999' -NoNewline
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'stop' -ExploreDir $session }
    Assert-Eq 0 $run.Result 'stop of an app that is gone is fine'
    Assert-True (-not (Test-Path -LiteralPath $session)) 'stop removes the session folder'
} finally {
    Remove-Item env:CLICKTEST_CONFIG -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

Complete-Tests
