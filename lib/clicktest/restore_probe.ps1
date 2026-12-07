# Runs quser on the Target and moves the Active session, if any, to the
# console with tscon.exe. Windows-only. restore.sh sends it after
# restore_judge.ps1, which defines Get-ActiveSessionId. Prints one MOVE= line.
$ErrorActionPreference = 'Stop'

$quserLines = quser 2>$null
$sessionId = Get-ActiveSessionId -QuserLines $quserLines

if (-not $sessionId) {
    Write-Output 'MOVE=skipped: no Active session found by quser'
} else {
    try {
        & "$env:windir\System32\tscon.exe" $sessionId /dest:console 2>&1 | Out-Null
        Write-Output "MOVE=attempted sessionId=$sessionId"
    } catch {
        Write-Output "MOVE=failed sessionId=$sessionId error=$($_.Exception.Message)"
    }
}
