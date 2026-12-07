# Unit tests for Get-ActiveSessionId in infra/azure/bootstrap.ps1: the
# function the "Disconnect to console" shortcut's script uses to find the
# session to move to the console. bootstrap.ps1 only runs for real on a fresh
# Windows machine, so the function is taken out of its text and tested here.
#   pwsh -NoProfile -File tests/azure/bootstrap_disconnect_script_test.ps1
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $repoRoot 'tests/clicktest/win_assert.ps1')

# The declaration's closing brace is the first line that is just "}".
$text = Get-Content -LiteralPath (Join-Path $repoRoot 'infra/azure/bootstrap.ps1') -Raw
$start = $text.IndexOf('function Get-ActiveSessionId {')
if ($start -lt 0) { throw "No 'function Get-ActiveSessionId {' in infra/azure/bootstrap.ps1" }
$end = $text.IndexOf("`n}", $start)
Invoke-Expression $text.Substring($start, $end - $start + 2)

$header = ' USERNAME              SESSIONNAME        ID  STATE   IDLE TIME  LOGON TIME'
Assert-Eq '1' (Get-ActiveSessionId -QuserLines @($header, '>agent                 console             1  Active      .     12/2/2026 9:00 AM')) 'the Active console session'
Assert-Eq '2' (Get-ActiveSessionId -QuserLines @($header, '>agent                 rdp-tcp#12          2  Active      .     12/2/2026 9:00 AM')) 'the Active Remote Desktop session'
Assert-Eq $null (Get-ActiveSessionId -QuserLines @($header, ' agent                                     2  Disc        .     12/2/2026 9:00 AM')) 'nothing when every session is disconnected'
Assert-Eq '3' (Get-ActiveSessionId -QuserLines @($header,
        ' otheruser                                 1  Disc        .     12/1/2026 8:00 AM',
        '>agent                 rdp-tcp#5           3  Active      .     12/2/2026 9:00 AM')) 'the Active row, after a disconnected one'
Assert-Eq $null (Get-ActiveSessionId -QuserLines @()) 'nothing when quser printed nothing'
Assert-Eq $null (Get-ActiveSessionId -QuserLines $null) 'nothing for $null'
Assert-Eq $null (Get-ActiveSessionId -QuserLines @($header)) 'nothing for a header alone'

Complete-Tests
