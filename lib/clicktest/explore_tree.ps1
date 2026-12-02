# The body of "explore-tree.sh" (ticket #48): dumps the UI Automation tree
# of the app window found by {{PID_FILE}} to {{OUTPUT_PATH}} -- control type,
# name, AutomationId, enabled state and bounds for every element (Spec #40,
# user story 18) -- for lib/clicktest/explore.sh to then bring back to the
# caller. Each property is read independently, the same defence
# tests/FrontDesk.ClickTests/Shared/ClickTestBase.cs's own tree dump uses:
# one element refusing one property (seen live on the hosted runner, per
# that file's own comment) must not blank the rest of the element, or the
# rest of the tree.
function Write-ExploreNode($element, $depth, $writer) {
  $indent = ' ' * ($depth * 2)
  try { $controlType = $element.Current.ControlType.ProgrammaticName } catch { $controlType = "<unavailable: $($_.Exception.Message)>" }
  try { $name = $element.Current.Name } catch { $name = "<unavailable: $($_.Exception.Message)>" }
  try { $automationId = $element.Current.AutomationId } catch { $automationId = "<unavailable: $($_.Exception.Message)>" }
  try { $enabled = $element.Current.IsEnabled } catch { $enabled = "<unavailable: $($_.Exception.Message)>" }
  try { $bounds = $element.Current.BoundingRectangle } catch { $bounds = "<unavailable: $($_.Exception.Message)>" }
  $writer.WriteLine("$indent$controlType Name=`"$name`" AutomationId=`"$automationId`" Enabled=$enabled Bounds=$bounds")

  try {
    $children = $element.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
  } catch {
    $writer.WriteLine("$indent  <could not enumerate children: $($_.Exception.Message)>")
    return
  }
  foreach ($child in $children) {
    Write-ExploreNode $child ($depth + 1) $writer
  }
}

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$exploreAppPid = [int](Get-Content -LiteralPath '{{PID_FILE}}')
$exploreCondition = New-Object System.Windows.Automation.PropertyCondition(
  [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $exploreAppPid)
$exploreWindow = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
  [System.Windows.Automation.TreeScope]::Children, $exploreCondition)
if ($exploreWindow -eq $null) {
  throw "No window found for process id $exploreAppPid. Has the app been started with explore-app.sh start?"
}

$exploreWriter = New-Object System.IO.StreamWriter('{{OUTPUT_PATH}}')
Write-ExploreNode $exploreWindow 0 $exploreWriter
$exploreWriter.Close()
