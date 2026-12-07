# Body of "explore-tree.sh": writes the UI Automation tree of the app's
# window to {{OUTPUT_PATH}}, with control type, name, AutomationId, enabled
# state and bounds for every element. Rendered by explore.sh.
#
# Each property is read on its own, so one element refusing one property
# does not blank the rest of the tree.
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
$exploreWindow = Find-ExploreWindow $exploreAppPid
if ($exploreWindow -eq $null) {
  throw "No window found for process id $exploreAppPid. Has the app been started with explore-app.sh start?"
}

$exploreWriter = New-Object System.IO.StreamWriter('{{OUTPUT_PATH}}')
Write-ExploreNode $exploreWindow 0 $exploreWriter
$exploreWriter.Close()
