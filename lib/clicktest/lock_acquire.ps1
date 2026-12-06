# Atomically creates the lock file for the queue (ticket #50, Spec issue #40
# "Several agents on one Target"). Rendered by lib/clicktest/lock.sh's
# lock_try_acquire (token substitution via render_template) and run as a
# plain SSH command -- no Desktop session is needed to create a file.
#
# [System.IO.File]::Open(..., CreateNew, ...) is the same "fails if the file
# already exists" guarantee a POSIX open(O_CREAT|O_EXCL) gives: two runs
# racing to create this file cannot both succeed, so the lock is atomic.
# NEEDS A TARGET TO VERIFY FOR REAL -- see docs/adr/0007-queue-lock-and-isolation.md.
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
