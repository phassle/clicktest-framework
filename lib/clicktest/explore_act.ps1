# The body of "explore-act.sh" (ticket #48): acts on one element of the app
# window found by {{PID_FILE}}, found in turn by its AutomationId
# ({{AUTOMATION_ID}}) -- click, type or read (Spec #40, user story 19) --
# and writes the outcome to {{RESULT_PATH}} for lib/clicktest/explore.sh to
# bring back. {{TEXT_VALUE_B64}} (the "type" action's text) travels
# base64-encoded: render_template is a plain string substitution with no
# quoting of its own, so a search term containing a quote would otherwise
# break the script it lands in.
#
# Acts through UI Automation patterns, the same as a page object (ticket
# #34's pattern) and for the same reason: InvokePattern/ValuePattern reach
# the control directly through its UI Automation provider, so (confirmed
# live while building this ticket) they act correctly whether or not the
# app's window is focused or even visible on top -- unlike simulated mouse
# and keyboard input, which this script never falls back to; the click-test
# skill's own rule ("UI Automation patterns first") is the same rule.
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$exploreAppPid = [int](Get-Content -LiteralPath '{{PID_FILE}}')
$exploreWindowCondition = New-Object System.Windows.Automation.PropertyCondition(
  [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $exploreAppPid)
$exploreWindow = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
  [System.Windows.Automation.TreeScope]::Children, $exploreWindowCondition)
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
    # No ValuePattern (e.g. a label or a button): the element's Name is what
    # a user reads instead (ticket #31: "the AutomationId is the control's
    # Name" is the *id*; UIA's own Name property is still its displayed
    # text for these control types).
    $exploreResult = $exploreElement.Current.Name
  }
} else {
  throw "Unknown action '{{ACTION}}'. Use click, type or read."
}

$exploreResult | Out-File -LiteralPath '{{RESULT_PATH}}' -Encoding utf8 -NoNewline
