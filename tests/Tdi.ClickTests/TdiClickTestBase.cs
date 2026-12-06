using System.Diagnostics;
using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Capturing;
using FlaUI.Core.Tools;
using FlaUI.UIA3;
using FrontDesk.ClickTests.Shared;
using NUnit.Framework;
using NUnit.Framework.Interfaces;

namespace Tdi.ClickTests;

/// <summary>
/// The base class for TDI's Click tests (Spec #77), the same shape as the
/// front desk app's ClickTestBase: it starts TDI, hands the test the page
/// objects, then takes the Evidence (a screenshot named after the test
/// method, a UI tree dump when it failed) and closes the app.
///
/// TDI starts with no signed-in user, so every test begins at the Sign In
/// dialog; a test account would change that (Spec #77, "Waiting for a test
/// account").
/// </summary>
public abstract class TdiClickTestBase
{
    public const string MainWindowName = "Timextender Data Integration";

    /// <summary>TDI is a large .NET Framework app: its first start on a Target took about 30 seconds.</summary>
    private static readonly TimeSpan StartTimeout = TimeSpan.FromSeconds(90);

    private Application? _app;
    private UIA3Automation? _automation;

    protected Window MainWindow { get; private set; } = null!;

    protected SignInDialog SignIn { get; private set; } = null!;

    [SetUp]
    public void StartApp()
    {
        StopLeftoverInstances();

        _automation = new UIA3Automation();
        var exe = TdiAppLocator.ResolveExePath();
        _app = Application.Launch(new ProcessStartInfo(exe) { WorkingDirectory = Path.GetDirectoryName(exe)! });

        MainWindow = WaitForTopLevelWindow(MainWindowName);
        var dialog = ClickTestWait.ForElement(
            () => MainWindow.FindFirstDescendant(cf => cf.ByName(SignInDialog.WindowName))?.AsWindow(),
            $"(window) {SignInDialog.WindowName}",
            StartTimeout);
        SignIn = new SignInDialog(dialog, _automation);
    }

    [TearDown]
    public void StopApp()
    {
        try
        {
            TakeScreenshot();
            DumpUiTreeOnFailure();
        }
        finally
        {
            CloseApp();
            _automation?.Dispose();
        }
    }

    /// <summary>
    /// A TDI left running by an earlier run or by hand would show its own
    /// dialog on top, and a test could find that one instead. The Target is
    /// a test machine: any timeXtender process on it is a leftover.
    /// </summary>
    private static void StopLeftoverInstances()
    {
        foreach (var process in Process.GetProcessesByName("timeXtender"))
        {
            try
            {
                process.Kill(entireProcessTree: true);
                process.WaitForExit(10_000);
            }
            catch (InvalidOperationException)
            {
                // It exited on its own in the meantime.
            }
        }
    }

    private Window WaitForTopLevelWindow(string name)
    {
        var result = Retry.WhileNull(
            () => _app!.GetAllTopLevelWindows(_automation!).FirstOrDefault(w => w.Name == name),
            timeout: StartTimeout,
            interval: ClickTestWait.PollingInterval,
            ignoreException: true);

        if (!result.Success || result.Result is null)
        {
            throw new TimeoutException($"TDI's window '{name}' did not appear within {StartTimeout.TotalSeconds:0}s.");
        }

        return result.Result;
    }

    private void TakeScreenshot()
    {
        var path = Path.Combine(ClickTestEvidence.ResolveDirectory(), $"{SafeTestName()}.png");
        Capture.Screen().ToFile(path);
        TestContext.AddTestAttachment(path, "Screenshot of the app at the end of the test.");
    }

    private void DumpUiTreeOnFailure()
    {
        if (TestContext.CurrentContext.Result.Outcome.Status != TestStatus.Failed || MainWindow is null)
        {
            return;
        }

        var path = Path.Combine(ClickTestEvidence.ResolveDirectory(), $"{SafeTestName()}.tree.txt");
        try
        {
            using var writer = new StreamWriter(path);
            WriteElement(writer, MainWindow, 0);
        }
        catch (Exception ex)
        {
            File.WriteAllText(path, $"Could not dump the UI tree: {ex.Message}");
        }

        TestContext.AddTestAttachment(path, "UI Automation tree dump, taken because the test failed.");
    }

    private static void WriteElement(TextWriter writer, AutomationElement element, int depth)
    {
        var indent = new string(' ', depth * 2);
        writer.WriteLine(
            $"{indent}{Read(() => element.ControlType)} Name=\"{Read(() => element.Name)}\" " +
            $"AutomationId=\"{Read(() => element.AutomationId)}\" Class=\"{Read(() => element.ClassName)}\" " +
            $"Enabled={Read(() => element.IsEnabled)} Bounds={Read(() => element.BoundingRectangle)}");

        AutomationElement[] children;
        try
        {
            children = element.FindAllChildren();
        }
        catch (Exception ex)
        {
            writer.WriteLine($"{indent}  <could not enumerate children: {ex.Message}>");
            return;
        }

        foreach (var child in children)
        {
            WriteElement(writer, child, depth + 1);
        }
    }

    private static string Read<T>(Func<T> read)
    {
        try
        {
            return read()?.ToString() ?? "null";
        }
        catch (Exception ex)
        {
            return $"<unavailable: {ex.Message}>";
        }
    }

    /// <summary>
    /// The main window is disabled while the Sign In dialog is open, so a
    /// polite close may do nothing: the process is ended after 5 seconds, as
    /// for the front desk app (ticket 30).
    /// </summary>
    private void CloseApp()
    {
        if (_app is null)
        {
            return;
        }

        try
        {
            _app.Close();
            var closed = Retry.WhileFalse(
                () => _app.HasExited,
                timeout: TimeSpan.FromSeconds(5),
                interval: ClickTestWait.PollingInterval,
                ignoreException: true);

            if (!closed.Success)
            {
                _app.Kill();
            }
        }
        finally
        {
            _app.Dispose();
        }
    }

    private static string SafeTestName() =>
        string.Join("_", TestContext.CurrentContext.Test.Name.Split(Path.GetInvalidFileNameChars()));
}
