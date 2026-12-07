# Body of "explore-screenshot.sh": saves the app's window as a PNG at
# {{OUTPUT_PATH}}. Rendered by explore.sh.
#
# PrintWindow with PW_RENDERFULLCONTENT (2) draws the window's real content
# even when another window covers it. Raising the window first is not
# reliable: Windows' focus-stealing prevention can refuse it.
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
$exploreWindow = Find-ExploreWindow $exploreAppPid
if ($exploreWindow -eq $null) {
  throw "No window found for process id $exploreAppPid. Has the app been started with explore-app.sh start?"
}

$exploreBitmap = [ClickTestExploreScreenshot]::Capture([IntPtr]$exploreWindow.Current.NativeWindowHandle)
$exploreBitmap.Save('{{OUTPUT_PATH}}', [System.Drawing.Imaging.ImageFormat]::Png)
$exploreBitmap.Dispose()
