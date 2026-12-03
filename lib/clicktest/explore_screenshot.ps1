# The body of "explore-screenshot.sh" (ticket #48): captures the app window
# found by {{PID_FILE}} (written by explore-app.sh start) to {{OUTPUT_PATH}},
# for lib/clicktest/explore.sh to then bring back to the caller's own
# checkout (Spec #40, user story 17: "a script that brings back a screenshot
# of the app window").
#
# PrintWindow with PW_RENDERFULLCONTENT (2) renders the window's real content
# into the bitmap even when another window covers it, or it is not the
# foreground window -- measured live while building this ticket:
# SetForegroundWindow, even combined with AttachThreadInput, could not
# reliably raise a window owned by a different session's foreground chain
# (Windows' own focus-stealing prevention), while PrintWindow with this flag
# captured the app correctly regardless. See
# docs/adr/0009-click-test-pattern-and-explore-scripts.md.
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Drawing;
public class ClickTestExploreScreenshot {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
  public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  public static Bitmap Capture(IntPtr hWnd) {
    RECT windowBounds;
    GetWindowRect(hWnd, out windowBounds);
    var bitmap = new Bitmap(windowBounds.Right - windowBounds.Left, windowBounds.Bottom - windowBounds.Top);
    var graphics = Graphics.FromImage(bitmap);
    var deviceContext = graphics.GetHdc();
    PrintWindow(hWnd, deviceContext, 2);
    graphics.ReleaseHdc(deviceContext);
    graphics.Dispose();
    return bitmap;
  }
}
"@

$exploreAppPid = [int](Get-Content -LiteralPath '{{PID_FILE}}')
$exploreCondition = New-Object System.Windows.Automation.PropertyCondition(
  [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $exploreAppPid)
$exploreWindow = [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
  [System.Windows.Automation.TreeScope]::Children, $exploreCondition)
if ($exploreWindow -eq $null) {
  throw "No window found for process id $exploreAppPid. Has the app been started with explore-app.sh start?"
}

$exploreBitmap = [ClickTestExploreScreenshot]::Capture([IntPtr]$exploreWindow.Current.NativeWindowHandle)
$exploreBitmap.Save('{{OUTPUT_PATH}}', [System.Drawing.Imaging.ImageFormat]::Png)
$exploreBitmap.Dispose()
