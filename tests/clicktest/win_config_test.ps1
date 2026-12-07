# Unit tests for lib/clicktest/win/Config.ps1: reading clicktest.config.
#   powershell -NoProfile -File tests/clicktest/win_config_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot 'win_assert.ps1')
. (Join-Path $repoRoot 'lib/clicktest/win/Config.ps1')

$lines = @(
    '# a comment',
    '',
    "CLICKTEST_SOLUTION=FrontDesk.sln`r",
    'CLICKTEST_FILTER=FullyQualifiedName~FrontDesk.ClickTests',
    'CLICKTEST_V2_NAME=has=equals',
    'CLICKTEST_APP_ARGS=--data copy:a/b.db --title "two words" --opt=x',
    'OTHER=ignored',
    'clicktest_lower=ignored'
)
$config = ConvertFrom-ClicktestConfig -Lines $lines -Environment @{}
Assert-Eq 'FrontDesk.sln' $config['CLICKTEST_SOLUTION'] 'reads a value and drops a trailing CR'
Assert-Eq 'FullyQualifiedName~FrontDesk.ClickTests' $config['CLICKTEST_FILTER'] 'keeps ~ and dots in a value'
Assert-Eq 'has=equals' $config['CLICKTEST_V2_NAME'] 'a key may hold digits, and a value may hold ='
Assert-Eq '--data copy:a/b.db --title "two words" --opt=x' $config['CLICKTEST_APP_ARGS'] 'CLICKTEST_APP_ARGS keeps its spaces, quotes and = as written'
Assert-True (-not $config.ContainsKey('OTHER')) 'ignores keys that do not start with CLICKTEST_'
Assert-Eq 4 $config.Count 'ignores comments, blank lines and lowercase keys'

$config = ConvertFrom-ClicktestConfig -Lines $lines -Environment @{ CLICKTEST_SOLUTION = 'Other.sln'; CLICKTEST_PROJECT = 'p.csproj' }
Assert-Eq 'Other.sln' $config['CLICKTEST_SOLUTION'] 'an environment variable of the same name wins over the file'
Assert-Eq 'p.csproj' $config['CLICKTEST_PROJECT'] 'an environment variable counts when the file lacks the key'

$config = ConvertFrom-ClicktestConfig -Lines $lines -Environment @{ CLICKTEST_APP_ARGS = '--other "x y"' }
Assert-Eq '--other "x y"' $config['CLICKTEST_APP_ARGS'] 'CLICKTEST_APP_ARGS from the environment wins over the file'

$config = ConvertFrom-ClicktestConfig -Lines $lines -Environment @{ CLICKTEST_SOLUTION = '' }
Assert-Eq 'FrontDesk.sln' $config['CLICKTEST_SOLUTION'] 'an empty environment variable does not win'

$config = ConvertFrom-ClicktestConfig -Lines @() -Environment @{}
Assert-Eq 0 $config.Count 'no lines give an empty config'

$folder = New-TestFolder
try {
    Set-Content -LiteralPath (Join-Path $folder 'clicktest.config') -Value 'CLICKTEST_PROJECT=from-file.csproj'
    $config = Get-ClicktestConfig -SourceDir $folder
    $expected = if ($env:CLICKTEST_PROJECT) { $env:CLICKTEST_PROJECT } else { 'from-file.csproj' }
    Assert-Eq $expected $config['CLICKTEST_PROJECT'] 'Get-ClicktestConfig reads clicktest.config in the source folder'

    $config = Get-ClicktestConfig -SourceDir (Join-Path $folder 'missing')
    Assert-True ($null -ne $config) 'a missing clicktest.config is not an error'
} finally {
    Remove-Item -LiteralPath $folder -Recurse -Force
}

Assert-Eq '' (Get-MissingConfigMessage -Config @{ CLICKTEST_SOLUTION = 'a'; CLICKTEST_PROJECT = 'b'; CLICKTEST_FILTER = 'c' }) 'a complete config needs no message'
Assert-True ((Get-MissingConfigMessage -Config @{ CLICKTEST_SOLUTION = 'a' }) -like '*CLICKTEST_PROJECT*') 'a config without the project says what is missing'

Complete-Tests
