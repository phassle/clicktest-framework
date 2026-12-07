# Deletes run folders on the Target that are older than 24 hours, except the
# ones listed as spared. lock.sh fills in the placeholders and runs this as a
# plain SSH command at the start of each ssh:// mode run.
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
