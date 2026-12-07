using ClickTests.Shared;
using FlaUI.Core.AutomationElements;

namespace {{APP}}.ClickTests;

/// <summary>
/// The app's parts of <see cref="ClickTestBase{TPage}"/>. The base class
/// starts the app before each test, waits for its main window, and after
/// the test takes the screenshot, dumps the UI tree on failure and closes it.
/// </summary>
public abstract class {{APP}}ClickTestBase : ClickTestBase<MainWindowPage>
{
    // The project reference puts the .exe next to the test binaries.
    protected override string ResolveExePath() =>
        Path.Combine(AppContext.BaseDirectory, "{{APP_EXE}}");

    protected override MainWindowPage CreatePage(Window window) => new(window);

    // FILL IN, if the app reads or writes a file, or needs a fixed date:
    // give each test its own start state and pass it as arguments. For an
    // app that opens a data file given as --data <path>:
    //
    // private string? _dataCopy;
    //
    // protected override void CreateStartState()
    // {
    //     _dataCopy = Path.Combine(Path.GetTempPath(), $"start-{Guid.NewGuid():N}.db");
    //     File.Copy(Path.Combine(AppContext.BaseDirectory, "fixtures", "start.db"), _dataCopy);
    // }
    //
    // protected override string LaunchArguments() => $"--data \"{_dataCopy}\"";
    //
    // protected override void RemoveStartState()
    // {
    //     if (_dataCopy is not null)
    //     {
    //         File.Delete(_dataCopy);
    //     }
    // }
}
