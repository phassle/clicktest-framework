# Deletes per-run folders under RUN_REMOTE_BASE_DIR older than 24 hours,
# except the ones named in SPARE_RUN_IDS (ticket #50: "folders older than 24
# hours are deleted at the start of a run, except the lock holder's").
# Rendered by lib/clicktest/lock.sh's run_cleanup_old_folders and run as a
# plain SSH command -- no Desktop session is needed to delete a folder.
# NEEDS A TARGET TO VERIFY FOR REAL.
$BaseDir = '{{RUN_REMOTE_BASE_DIR}}'
$SpareList = @('{{SPARE_RUN_IDS}}' -split ',' | Where-Object { $_ -ne '' })
$Cutoff = (Get-Date).ToUniversalTime().AddHours(-24)

if (Test-Path -LiteralPath $BaseDir) {
    Get-ChildItem -LiteralPath $BaseDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        if ($SpareList -contains $_.Name) {
            Write-Output ('SPARED=' + $_.Name)
        } elseif ($_.LastWriteTimeUtc -lt $Cutoff) {
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            Write-Output ('DELETED=' + $_.Name)
        }
    }
}
