using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Capturing;
using FlaUI.Core.Tools;
using FlaUI.UIA3;
using NUnit.Framework;
using NUnit.Framework.Interfaces;

namespace TrivialApp.ClickTests.Shared;

/// <summary>
/// One shared base class for every Click test against the trivial app
/// (ticket 34's page-object pattern): it starts the app, hands the test the
/// main window's page object, then takes the Evidence and closes the app. A
/// Click test itself holds no AutomationId, no FlaUI call and no wait.
/// </summary>
public abstract class ClickTestBase
{
    private Application? _app;
    private UIA3Automation? _automation;

    protected TrivialAppWindow MainWindow { get; private set; } = null!;

    [SetUp]
    public void StartApp()
    {
        _automation = new UIA3Automation();
        _app = Application.Launch(TrivialAppLocator.ResolveExePath());

        var window = ClickTestWait.ForMainWindow(_app, _automation);
        MainWindow = new TrivialAppWindow(window);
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

    private void TakeScreenshot()
    {
        var evidenceDir = ClickTestEvidence.ResolveDirectory();
        var path = Path.Combine(evidenceDir, $"{SafeTestName()}.png");
        Capture.Screen().ToFile(path);
        TestContext.AddTestAttachment(path, "Screenshot of the app at the end of the test.");
    }

    private void DumpUiTreeOnFailure()
    {
        if (TestContext.CurrentContext.Result.Outcome.Status != TestStatus.Failed || _app is null || _automation is null)
        {
            return;
        }

        var evidenceDir = ClickTestEvidence.ResolveDirectory();
        var path = Path.Combine(evidenceDir, $"{SafeTestName()}.tree.txt");

        try
        {
            var window = _app.GetMainWindow(_automation)
                ?? throw new InvalidOperationException("The app's main window was not found.");
            using var writer = new StreamWriter(path);
            WriteElement(writer, window, 0);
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
            $"{indent}{element.ControlType} Name=\"{element.Name}\" AutomationId=\"{element.AutomationId}\" " +
            $"Enabled={element.IsEnabled} Bounds={element.BoundingRectangle}");

        foreach (var child in element.FindAllChildren())
        {
            WriteElement(writer, child, depth + 1);
        }
    }

    private void CloseApp()
    {
        if (_app is null)
        {
            return;
        }

        try
        {
            _app.Close();

            // Ticket 30: "if the app does not close within 5 seconds, the test ends the process".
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
