# The pure part of `clicktest restore`'s "move to console" step: given
# already-captured `quser`-style text, finds the session id to hand to
# `tscon.exe ... /dest:console`. It calls no cmdlet that only works on
# Windows or only inside a Desktop session, so it runs under pwsh anywhere
# (including on a Mac) and is unit-tested there (see
# tests/clicktest/restore_judge_test.ps1).
#
# Gathering the raw `quser` text on the real Target is a separate step -- see
# restore_probe.ps1 -- kept apart from this file so that the logic below can
# be tested without a Target. Mirrors the judge.ps1/probe.ps1 split for the
# Readiness check.

# Get-ActiveSessionId: scans quser-style lines (the header row, then one data
# row per session) and returns the ID of the first row whose STATE is
# Active, or $null when none is. The Spec treats active-on-console and
# active-over-Remote-Desktop the same (ticket #26), so this returns whichever
# session is Active without caring which kind it is; `tscon ... /dest:console`
# is a no-op-ish, safe call to make on a session that is already on the
# console (see docs/adr/0003-run-over-ssh.md).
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
