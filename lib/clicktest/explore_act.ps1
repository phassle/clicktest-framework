# Body of "explore-act.sh": clicks, types into or reads the element with
# AutomationId {{AUTOMATION_ID}} in the app's window and writes the outcome
# to {{RESULT_PATH}}. Rendered by explore.sh. The text to type arrives
# base64-encoded, so a quote in it cannot break this script.
#
# Acts through UI Automation patterns, like a page object. They reach the
# control directly, so they work even when the window is covered or not
# focused. This script never falls back to simulated mouse or keyboard input.
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$exploreAppPid = [int](Get-Content -LiteralPath '{{PID_FILE}}')
$exploreWindow = Find-ExploreWindow $exploreAppPid
if ($exploreWindow -eq $null) {
  throw "No window found for process id $exploreAppPid. Has the app been started with explore-app.sh start?"
}

$exploreElementCondition = New-Object System.Windows.Automation.PropertyCondition(
  [System.Windows.Automation.AutomationElement]::AutomationIdProperty, '{{AUTOMATION_ID}}')
$exploreElement = $exploreWindow.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $exploreElementCondition)
if ($exploreElement -eq $null) {
  throw "No element with AutomationId '{{AUTOMATION_ID}}' was found in the app's window."
}

$exploreAction = '{{ACTION}}'
$exploreResult = ''
if ($exploreAction -eq 'click') {
  $explorePattern = $exploreElement.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
  $explorePattern.Invoke()
  $exploreResult = 'OK'
} elseif ($exploreAction -eq 'type') {
  $exploreText = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('{{TEXT_VALUE_B64}}'))
  $explorePattern = $exploreElement.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
  $explorePattern.SetValue($exploreText)
  $exploreResult = 'OK'
} elseif ($exploreAction -eq 'read') {
  try {
    $explorePattern = $exploreElement.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    $exploreResult = $explorePattern.Current.Value
  } catch {
    # No ValuePattern (a label or a button): read the displayed text instead.
    $exploreResult = $exploreElement.Current.Name
  }
} else {
  throw "Unknown action '{{ACTION}}'. Use click, type or read."
}

$exploreResult | Out-File -LiteralPath '{{RESULT_PATH}}' -Encoding utf8 -NoNewline
