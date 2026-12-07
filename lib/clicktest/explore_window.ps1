# Find-ExploreWindow finds the app's window by process id, among the
# desktop's top-level windows. It returns $null when there is none:
# explore_launch.ps1 polls it, the other bodies throw their own message.
#
# explore.sh's render_explore_script puts this file in front of every
# explore_*.ps1 body. A script goes to the Target as one block of text over
# SSH, so there is no second file there to dot-source.
# Must stay Windows PowerShell 5.1 compatible (the Target's SSH shell).
function Find-ExploreWindow($processId) {
  Add-Type -AssemblyName UIAutomationClient
  Add-Type -AssemblyName UIAutomationTypes
  $condition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $processId)
  return [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
    [System.Windows.Automation.TreeScope]::Children, $condition)
}
