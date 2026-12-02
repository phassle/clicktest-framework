# Gathers `quser` on the Target and, if an Active session is found, moves it
# onto the physical console with `tscon.exe ... /dest:console` (ticket #26's
# decision). Windows-only (quser, tscon.exe), so this cannot be unit-tested
# on a Mac; see restore_judge.ps1 and tests/clicktest/restore_judge_test.ps1
# for the part that is. This script is sent to the Target as-is (concatenated
# after restore_judge.ps1, so Get-ActiveSessionId is already defined) by
# lib/clicktest/restore.sh's move_session_to_console, and prints only a
# single MOVE= line on stdout.
#
# NEEDS A TARGET TO VERIFY: this has not yet been run against a real Target
# with a genuinely disconnected Remote Desktop session -- see
# docs/adr/0003-run-over-ssh.md's "Restore command" section, which marks this
# as pending live proof, and the written steps in
# infra/azure/HUMAN-CHECKLIST-44.md.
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
