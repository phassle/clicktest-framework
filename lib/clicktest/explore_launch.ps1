# Body of "explore-app.sh start": starts the built app and waits up to 30s
# for its window. Rendered by explore.sh and run in the Desktop session.
#
# The window is found with Find-ExploreWindow, by process id.
# Process.MainWindowHandle stays zero for a window opened from a scheduled
# task, even when the window is visible, so it cannot be used.
Set-Location '{{REMOTE_DIR}}'
$exploreProcess = Start-Process -FilePath '{{EXE_PATH}}' -ArgumentList '{{APP_ARGS}}' -PassThru
$exploreProcess.Id | Out-File -FilePath '{{PID_FILE}}' -Encoding ascii -NoNewline

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$exploreDeadline = (Get-Date).AddSeconds(30)
$exploreWindow = $null
while ((Get-Date) -lt $exploreDeadline) {
  $exploreWindow = Find-ExploreWindow $exploreProcess.Id
  if ($exploreWindow -ne $null) { break }
  Start-Sleep -Milliseconds 300
}
if ($exploreWindow -eq $null) {
  throw "The app's window did not appear within 30s of starting process $($exploreProcess.Id)."
}
