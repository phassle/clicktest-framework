using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Capturing;
using FlaUI.Core.Tools;
using FlaUI.UIA3;
using NUnit.Framework;
using NUnit.Framework.Interfaces;

namespace FrontDesk.ClickTests.Shared;

/// <summary>
/// One shared base class for every Click test against the front desk app
/// (ticket 34's page-object pattern, lifted from the trivial app's own
/// ClickTestBase by ticket 46): it copies the fixture database to a
/// temporary file, starts the app against the copy with a fixed "today"
/// (Spec 40: "Each Click test copies the fixture to a temporary file and
/// starts the app against the copy"), hands the test the main window's page
/// object, then takes the Evidence, closes the app and deletes the
/// temporary copy. A Click test itself holds no AutomationId, no FlaUI call
/// and no wait.
/// </summary>
public abstract class ClickTestBase
{
    /// <summary>
    /// Every Scenario this ticket covers (AS-1, AS-4, AS-5, AS-6) is given
    /// as "Given the front desk app is open on 2026-01-15" (Spec 40,
    /// "Scenarios"): one fixed date is all any of them need.
    /// </summary>
    public const string FixtureToday = "2026-01-15";

    private Application? _app;
    private UIA3Automation? _automation;
    private string? _fixtureDbPath;

    protected FrontDeskWindow MainWindow { get; private set; } = null!;

    [SetUp]
    public void StartApp()
    {
        _automation = new UIA3Automation();
        _fixtureDbPath = FixtureDatabase.CopyToTempFile();
        _app = Application.Launch(
            FrontDeskAppLocator.ResolveExePath(),
            $"--database \"{_fixtureDbPath}\" --today {FixtureToday}");

        var window = ClickTestWait.ForMainWindow(_app, _automation);
        MainWindow = new FrontDeskWindow(window);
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
            DeleteFixtureCopy();
        }
    }

    private void DeleteFixtureCopy()
    {
        if (_fixtureDbPath is null)
        {
            return;
        }

        try
        {
            File.Delete(_fixtureDbPath);
        }
        catch (IOException)
        {
            // Best-effort: a stray temp file is harmless, and never worth
            // failing an otherwise-passed test over.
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
        // Ticket 45: a single property can throw for a single element (seen
        // live on the hosted runner: UIA3 refused AutomationId on one
        // element with "property ... is not supported") without the whole
        // element, or the rest of the tree, being unreadable. The original
        // version let that exception escape WriteElement entirely, which
        // DumpUiTreeOnFailure's own try/catch then turned into a one-line
        // "Could not dump the UI tree: ..." in place of any tree at all --
        // exactly the failure this ticket's deliberate bug exists to catch,
        // so a dump that cannot fail on one element is what the acceptance
        // criterion ("writes a dump of the UI Automation tree") needs. Each
        // property below is read independently, so one unreadable property
        // shows as "<unavailable: ...>" instead of hiding every other
        // property and every other element.
        var indent = new string(' ', depth * 2);
        writer.WriteLine(
            $"{indent}{ReadProperty(() => element.ControlType)} " +
            $"Name=\"{ReadProperty(() => element.Name)}\" " +
            $"AutomationId=\"{ReadProperty(() => element.AutomationId)}\" " +
            $"Enabled={ReadProperty(() => element.IsEnabled)} " +
            $"Bounds={ReadProperty(() => element.BoundingRectangle)}");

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

    private static string ReadProperty<T>(Func<T> read)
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
