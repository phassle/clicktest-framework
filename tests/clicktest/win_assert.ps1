# The assertions the win_*_test.ps1 files share. No Pester: the Target has
# none. Dot-source it, assert, then end with Complete-Tests.
$script:testsRun = 0
$script:failures = 0

function Assert-True {
    param([bool] $Condition, [string] $Message)
    $script:testsRun++
    if ($Condition) {
        Write-Output "PASS: $Message"
    } else {
        Write-Output "FAIL: $Message"
        $script:failures++
    }
}

function Assert-Eq {
    param($Expected, $Actual, [string] $Message)
    Assert-True ($Expected -eq $Actual) "$Message (expected '$Expected', got '$Actual')"
}

function New-TestFolder {
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ('clicktest-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $path | Out-Null
    $path
}

function Complete-Tests {
    Write-Output ''
    Write-Output "$script:testsRun tests, $script:failures failures"
    if ($script:failures -gt 0) { exit 1 } else { exit 0 }
}
