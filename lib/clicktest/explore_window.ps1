# Shared by every explore_*.ps1 body (ticket #48 built four separate copies
# of this; review of Spec 40 finds and shares it): Find-ExploreWindow finds
# the app's window as one of the desktop's own top-level children, matched
# by the launched process's id -- the way UI Automation itself finds any
# top-level window, not by title or a handle. Measured live while building
# ticket #48: Process.MainWindowHandle stays zero for a WinForms window
# raised by a task outside the caller's own interactive session, even once
# the window is fully visible; see docs/adr/0009-click-test-pattern-and-
# explore-scripts.md.
#
# Returns $null rather than throwing: explore_launch.ps1 polls this in a
# loop until its own 30s deadline; explore_act.ps1, explore_tree.ps1 and
# explore_screenshot.ps1 each throw their own message the moment this
# returns $null, since they expect the app to already be running.
#
# This file has no life of its own on the Target: it is concatenated ahead
# of each explore_*.ps1 body at render time, by explore.sh's
# render_explore_script, the same way restore.sh already concatenates
# restore_judge.ps1 ahead of restore_probe.ps1 (see lib/clicktest/common.sh's
# own note on how .ps1 files are sent -- a Target-touching script is never
# installed on the Target as separate files PowerShell could dot-source; it
# is sent as one block of text over SSH). Windows PowerShell 5.1 compatible
# (the Target's default SSH shell): no null-coalescing operator, no ternary.
function Find-ExploreWindow($processId) {
  Add-Type -AssemblyName UIAutomationClient
  Add-Type -AssemblyName UIAutomationTypes
  $condition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $processId)
  return [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
    [System.Windows.Automation.TreeScope]::Children, $condition)
}
