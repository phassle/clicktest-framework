# The body of "explore-app.sh start" (ticket #48): launches the already-built
# front desk app and waits for its window. Rendered by lib/clicktest/explore.sh
# and run through run_in_desktop_session, which wraps it so a failure (the
# window never appearing, the app not found) is reported rather than left to
# time out silently.
#
# Start-Process does not block, and Process.MainWindowHandle was measured
# live (ticket #48) to stay zero for a WinForms window raised by a task
# outside the caller's own interactive session, even once the window is
# fully visible -- so the app's window is found the same way UI Automation
# itself finds any top-level window: as one of the desktop's own children,
# matched by the launched process's id, not by its title or a handle. See
# docs/adr/0009-click-test-pattern-and-explore-scripts.md.
Set-Location '{{REMOTE_DIR}}'
$exploreProcess = Start-Process -FilePath '{{EXE_PATH}}' -ArgumentList '{{APP_ARGS}}' -PassThru
$exploreProcess.Id | Out-File -FilePath '{{PID_FILE}}' -Encoding ascii -NoNewline

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$exploreDeadline = (Get-Date).AddSeconds(30)
$exploreWindow = $null
while ((Get-Date) -lt $exploreDeadline) {
  $exploreCondition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $exploreProcess.Id)
  $exploreWindow = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
    [System.Windows.Automation.TreeScope]::Children, $exploreCondition)
  if ($exploreWindow -ne $null) { break }
  Start-Sleep -Milliseconds 300
}
if ($exploreWindow -eq $null) {
  throw "The app's window did not appear within 30s of starting process $($exploreProcess.Id)."
}
