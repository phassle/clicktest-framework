# Removes the lock file, but only when RUN_ID is still the lock's own owner
# (ticket #50). Rendered by lib/clicktest/lock.sh's release_lock and run as a
# plain SSH command. The ownership check is defensive, not load-bearing in
# the common case: by the time a run releases its own lock, nothing else
# should have been able to acquire it first. NEEDS A TARGET TO VERIFY FOR REAL.
$LockPath = '{{LOCK_PATH}}'
$RunId = '{{RUN_ID}}'

if (-not (Test-Path -LiteralPath $LockPath)) {
    Write-Output 'LOCK_RELEASE=absent'
} else {
    $ownerLine = Get-Content -LiteralPath $LockPath | Where-Object { $_ -like 'RUN_ID=*' } | Select-Object -First 1
    if ($ownerLine -eq ('RUN_ID=' + $RunId)) {
        Remove-Item -LiteralPath $LockPath -Force -ErrorAction SilentlyContinue
        Write-Output 'LOCK_RELEASE=removed'
    } else {
        Write-Output 'LOCK_RELEASE=not-owner'
    }
}
