# clicktest.config: what the run builds and tests. Lines are
# CLICKTEST_<NAME>=value; anything else is ignored. A non-empty environment
# variable of the same name wins over the file.

function ConvertFrom-ClicktestConfig {
    param([string[]] $Lines = @(), [hashtable] $Environment = @{})
    $config = @{}
    foreach ($line in $Lines) {
        if ($line.TrimEnd("`r") -cmatch '^(CLICKTEST_[A-Z0-9_]+)=(.*)$') {
            $config[$Matches[1]] = $Matches[2]
        }
    }
    foreach ($key in $Environment.Keys) {
        if ($Environment[$key]) { $config[$key] = $Environment[$key] }
    }
    $config
}

# CLICKTEST_CONFIG names another file, as in the bash engine.
function Get-ClicktestConfig {
    param([Parameter(Mandatory = $true)] [string] $SourceDir)
    $path = $env:CLICKTEST_CONFIG
    if (-not $path) { $path = Join-Path $SourceDir 'clicktest.config' }
    $lines = @()
    if (Test-Path -LiteralPath $path) { $lines = @(Get-Content -LiteralPath $path) }
    $environment = @{}
    Get-ChildItem -Path 'env:CLICKTEST_*' | ForEach-Object { $environment[$_.Name] = $_.Value }
    ConvertFrom-ClicktestConfig -Lines $lines -Environment $environment
}

function Get-MissingConfigMessage {
    param([Parameter(Mandatory = $true)] [hashtable] $Config)
    $missing = @('CLICKTEST_SOLUTION', 'CLICKTEST_PROJECT', 'CLICKTEST_FILTER') | Where-Object { -not $Config[$_] }
    if (-not $missing) { return '' }
    'clicktest.config must name CLICKTEST_SOLUTION, CLICKTEST_PROJECT and CLICKTEST_FILTER (or set them in the environment). Missing: ' + ($missing -join ', ')
}
