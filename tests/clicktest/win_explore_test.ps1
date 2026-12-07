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

function Join-List { param($List) ($List | ForEach-Object { "<$_>" }) -join '' }
function ConvertTo-B64List { param([string[]] $Items) 'b64:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((($Items | ForEach-Object { "$_`0" }) -join ''))) }

# CLICKTEST_APP_ARGS: whitespace-separated; double quotes group, "" is empty.
$list = Split-AppArgumentText '--name app  --today 2026-01-15'
Assert-Eq '<--name><app><--today><2026-01-15>' (Join-List $list) 'whitespace separates arguments'
$list = Split-AppArgumentText '--title "two words" --empty "" --mixed=a" b"c'
Assert-Eq '<--title><two words><--empty><><--mixed=a bc>' (Join-List $list) 'double quotes group a value with spaces, and "" is an empty argument'
$list = Split-AppArgumentText 'only'
Assert-Eq 1 $list.Count 'one argument is a list of one'
$list = Split-AppArgumentText ''
Assert-Eq 0 $list.Count 'nothing is no arguments'
$list = Split-AppArgumentText $null
Assert-Eq 0 $list.Count 'an unset value is no arguments'
$threw = $false
try { Split-AppArgumentText '--title "open' | Out-Null } catch { $threw = $_.Exception.Message -like '*unclosed double quote*' }
Assert-True $threw 'an unclosed double quote is an error that says so'

# The arguments given after --, NUL-terminated and base64-encoded.
$list = ConvertFrom-AppArgumentList (ConvertTo-B64List @('a b', '', '-x', 'it''s "q"'))
Assert-Eq '<a b><><-x><it''s "q">' (Join-List $list) 'given arguments survive: spaces, an empty one, a leading dash, quotes'
$list = ConvertFrom-AppArgumentList 'b64:'
Assert-Eq 0 $list.Count 'b64: alone is an empty list'
$list = ConvertFrom-AppArgumentList (ConvertTo-B64List @(''))
Assert-Eq 1 $list.Count 'one empty argument is not an empty list'

$list = Get-ExploreAppArgumentList -Given '' -Config @{ CLICKTEST_APP_ARGS = '--a "b c"' }
Assert-Eq '<--a><b c>' (Join-List $list) 'without given arguments, CLICKTEST_APP_ARGS is used'
$list = Get-ExploreAppArgumentList -Given (ConvertTo-B64List @('--z')) -Config @{ CLICKTEST_APP_ARGS = '--a' }
Assert-Eq '<--z>' (Join-List $list) 'given arguments win over CLICKTEST_APP_ARGS'
$list = Get-ExploreAppArgumentList -Given 'b64:' -Config @{ CLICKTEST_APP_ARGS = '--a' }
Assert-Eq 0 $list.Count 'an empty given list starts the app with no arguments'
$list = Get-ExploreAppArgumentList -Given '' -Config @{}
Assert-Eq 0 $list.Count 'no CLICKTEST_APP_ARGS is no arguments'

# The command line the app gets, by the rules its runtime splits it with.
Assert-Eq '--a b' (Join-CommandLine @('--a', 'b')) 'plain arguments are not quoted'
Assert-Eq '--title "two words" ""' (Join-CommandLine @('--title', 'two words', '')) 'a space or an empty argument is quoted'
Assert-Eq '"say \"hi\""' (Join-CommandLine @('say "hi"')) 'a double quote is escaped'
Assert-Eq '"C:\x y\\"' (Join-CommandLine @('C:\x y\')) 'backslashes before the closing quote are doubled'
Assert-Eq 'C:\x\y' (Join-CommandLine @('C:\x\y')) 'backslashes elsewhere stay as they are'
Assert-Eq '' (Join-CommandLine @()) 'no arguments is an empty command line'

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
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'start' -ExploreDir (Join-Path $work 'session') -SourceDir $source }
    Assert-Eq 5 $run.Result 'start needs CLICKTEST_APP_EXE'
    Assert-True ($run.Text -like '*CLICKTEST_APP_EXE*') 'and says so'

    Add-Content -LiteralPath $env:CLICKTEST_CONFIG -Value 'CLICKTEST_APP_EXE=bin/App.exe'
    Add-Content -LiteralPath $env:CLICKTEST_CONFIG -Value 'CLICKTEST_APP_ARGS=--data copy:missing.db'
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'start' -ExploreDir (Join-Path $work 'session') -SourceDir $source }
    Assert-Eq 5 $run.Result 'a copy: of a file that is not there is a wrong call'
    Assert-True ($run.Text -like "*copy:missing.db*'missing.db' was not found*") 'and says which'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $work 'session'))) 'nothing is created for a wrong call'

    Set-Content -LiteralPath $env:CLICKTEST_CONFIG -Value @('CLICKTEST_SOLUTION=App.sln', 'CLICKTEST_APP_EXE=bin/App.exe', 'CLICKTEST_APP_ARGS=--title "open')
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'start' -ExploreDir (Join-Path $work 'session') -SourceDir $source }
    Assert-Eq 5 $run.Result 'a CLICKTEST_APP_ARGS with an unclosed quote is a wrong call'
    Assert-True ($run.Text -like '*CLICKTEST_APP_ARGS*unclosed double quote*') 'and says where'

    # copy: makes a per-session copy and puts its path in the argument.
    New-Item -ItemType Directory -Path (Join-Path $source 'data') | Out-Null
    Set-Content -LiteralPath (Join-Path $source 'data/app.db') -Value 'original' -NoNewline
    $session = Join-Path $work 'copied'
    $resolved = Resolve-CopyArguments -Arguments @('--data', 'copy:data/app.db', '--x', '') -SourceDir $source -CopyDir (Join-Path $session 'explore-copies')
    $copy = Join-Path (Join-Path (Join-Path $session 'explore-copies') 'data') 'app.db'
    Assert-Eq "<--data><$copy><--x><>" (Join-List $resolved.Arguments) 'copy:<path> becomes the path of the copy; the rest stay as they are'
    Assert-Eq $copy (@($resolved.Copies) -join ',') 'and the copy is listed'
    Assert-Eq 'original' (Get-Content -LiteralPath $copy -Raw) 'the copy holds the file'
    Set-Content -LiteralPath $copy -Value 'written by the app' -NoNewline
    Assert-Eq 'original' (Get-Content -LiteralPath (Join-Path $source 'data/app.db') -Raw) 'a write to the copy leaves the file in the source alone'
    $resolved = Resolve-CopyArguments -Arguments @('--x') -SourceDir $source -CopyDir (Join-Path $work 'none')
    Assert-Eq 0 @($resolved.Copies).Count 'no copy: is no copy'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $work 'none'))) 'and makes no copy folder'
    $threw = $false
    try { Resolve-CopyArguments -Arguments @('copy:data/app.db', 'copy:gone.db') -SourceDir $source -CopyDir (Join-Path $work 'partial') | Out-Null } catch { $threw = $_.Exception.Message -like "*copy:gone.db*" }
    Assert-True $threw 'a missing file is an error naming its argument'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $work 'partial'))) 'and nothing is copied before every file is found'

    Set-Content -LiteralPath (Join-Path $session 'app.pid') -Value '999999' -NoNewline
    $run = Invoke-Captured { Invoke-ClicktestExplore -Action 'stop' -ExploreDir $session }
    Assert-True (-not (Test-Path -LiteralPath $copy)) 'stop removes the copies'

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
