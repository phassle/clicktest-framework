# The pure part of `clicktest restore`: finds the session to move to the
# console in quser output. It runs under pwsh on any OS, so it is unit-tested
# without a Target (tests/clicktest/restore_judge_test.ps1).

# Get-ActiveSessionId: returns the ID of the first quser row whose STATE is
# Active, or $null. The first line is the header. Console and Remote Desktop
# sessions are treated alike.
function Get-ActiveSessionId {
    param([AllowNull()] [string[]] $QuserLines)

    if (-not $QuserLines -or $QuserLines.Count -lt 2) { return $null }

    $dataRows = $QuserLines | Select-Object -Skip 1
    foreach ($row in $dataRows) {
        if ($row -match '\bActive\b') {
            $fields = $row.TrimStart('>').Trim() -split '\s+'
            return $fields[2]
        }
    }
    return $null
}
