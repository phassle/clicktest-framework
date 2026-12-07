using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Capturing;
using FlaUI.Core.Tools;
using FlaUI.UIA3;
using NUnit.Framework;
using NUnit.Framework.Interfaces;

namespace ClickTests.Shared;

/// <summary>
/// The base class for every Click test. Before each test it creates the
/// app's start state, starts the app and hands the test the main window's
/// page object as <see cref="MainWindow"/>. After each test it takes a
/// screenshot, dumps the UI tree if the test failed, closes the app and
/// removes the start state. A subclass supplies the app's own parts; this
/// file names no app, so it copies into another test project unchanged.
/// </summary>
/// <typeparam name="TPage">The page object for the app's main window.</typeparam>
public abstract class ClickTestBase<TPage>
{
    private Application? _app;
    private UIA3Automation? _automation;

    /// <summary>The page object for the app's main window, made by <see cref="CreatePage"/>.</summary>
    protected TPage MainWindow { get; private set; } = default!;

    /// <summary>The full path of the built app's .exe.</summary>
    protected abstract string ResolveExePath();

    /// <summary>The page object for the main window, once it has appeared.</summary>
    protected abstract TPage CreatePage(Window window);

    /// <summary>The app's command-line arguments. Called after <see cref="CreateStartState"/>, so it can name what that made.</summary>
    protected virtual string LaunchArguments() => string.Empty;

    /// <summary>Puts what the app reads into a known state before each test, such as a fresh copy of a fixture.</summary>
    protected virtual void CreateStartState()
    {
    }

    /// <summary>Removes what <see cref="CreateStartState"/> made, after the app has closed.</summary>
    protected virtual void RemoveStartState()
    {
    }

    [SetUp]
    public void StartApp()
    {
        _automation = new UIA3Automation();
        CreateStartState();
        _app = Application.Launch(ResolveExePath(), LaunchArguments());

        var window = ClickTestWait.ForMainWindow(_app, _automation);
        MainWindow = CreatePage(window);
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
            RemoveStartState();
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
        // Each property is read on its own: UIA3 can refuse one property of
        // one element, and that must not hide the rest of the tree.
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

            // An app that has not closed within 5 seconds is ended.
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
