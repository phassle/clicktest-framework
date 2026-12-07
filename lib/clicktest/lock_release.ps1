# Removes the lock file, but only if RUN_ID still owns it. release_lock in
# lock.sh fills in the tokens and sends this over SSH.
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
