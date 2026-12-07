# Creates the lock file for the queue. lock_try_acquire in lock.sh fills in
# the LOCK_PATH and CONTENT tokens and sends this over SSH.
#
# FileMode CreateNew fails when the file already exists, so two runs racing
# for the lock cannot both create it.
$LockPath = '{{LOCK_PATH}}'
$Content = @'
{{CONTENT}}
'@

try {
    $fs = [System.IO.File]::Open($LockPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    try {
        $writer = New-Object System.IO.StreamWriter($fs)
        $writer.Write($Content)
        $writer.Flush()
    } finally {
        $fs.Dispose()
    }
    Write-Output 'LOCK_RESULT=acquired'
    exit 0
} catch [System.IO.IOException] {
    Write-Output 'LOCK_RESULT=held'
    if (Test-Path -LiteralPath $LockPath) {
        Get-Content -LiteralPath $LockPath
    }
    exit 0
} catch {
    Write-Output ('LOCK_RESULT=error message=' + $_.Exception.Message)
    exit 1
}
