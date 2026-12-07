using ClickTests.Shared;
using FlaUI.Core.AutomationElements;

namespace FrontDesk.ClickTests;

/// <summary>
/// The front desk app's parts of <see cref="ClickTestBase{TPage}"/>: each
/// test gets its own temporary copy of the fixture database, and the app
/// starts against that copy with a fixed "today".
/// </summary>
public abstract class FrontDeskClickTestBase : ClickTestBase<FrontDeskWindow>
{
    /// <summary>Every Scenario of Spec 40 starts "Given the front desk app is open on 2026-01-15".</summary>
    public const string FixtureToday = "2026-01-15";

    private string? _fixtureDbPath;

    protected override string ResolveExePath() => FrontDeskAppLocator.ResolveExePath();

    protected override void CreateStartState() => _fixtureDbPath = FixtureDatabase.CopyToTempFile();

    protected override string LaunchArguments() => $"--database \"{_fixtureDbPath}\" --today {FixtureToday}";

    protected override FrontDeskWindow CreatePage(Window window) => new(window);

    protected override void RemoveStartState()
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
            // A stray temp file is harmless, and never worth failing an
            // otherwise-passed test over.
        }

        _fixtureDbPath = null;
    }
}
