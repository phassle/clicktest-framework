using FlaUI.Core.AutomationElements;
using FrontDesk.ClickTests.Shared;

namespace FrontDesk.ClickTests;

/// <summary>
/// The page object for the front desk app's main window (ticket 34): the
/// only place that knows its AutomationId values and calls FlaUI. Offers
/// what a user can do and see, in the user's terms -- AC1's search, so far
/// (ticket 46).
/// </summary>
public sealed class FrontDeskWindow
{
    private readonly Window _window;

    public FrontDeskWindow(Window window)
    {
        _window = window;
    }

    /// <summary>Types into the search box and invokes Search, as a staff member would.</summary>
    public void SearchFor(string query)
    {
        var textBox = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("SearchTextBox"))?.AsTextBox(),
            "SearchTextBox");
        textBox.Text = query;

        var button = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("SearchButton"))?.AsButton(),
            "SearchButton");
        button.Invoke();
    }

    /// <summary>The text the status label currently shows ("Enter a name to search", "No members found", or empty once there are matches).</summary>
    public string StatusText => FindStatusLabel().Text;

    /// <summary>Waits for the status label to show the given text.</summary>
    public void WaitForStatusText(string expected) =>
        ClickTestWait.ForCondition(
            () => FindStatusLabel().Text == expected,
            $"StatusLabel text == \"{expected}\"");

    /// <summary>Waits for the results to include this member name with this member status (AC1: "Then the results include ...").</summary>
    public void WaitForResult(string name, string memberStatus) =>
        ClickTestWait.ForCondition(
            () => HasResult(name, memberStatus),
            $"results include \"{name}\" with member status \"{memberStatus}\"");

    /// <summary>Waits for the results grid to be empty (AC1: "the results are empty").</summary>
    public void WaitForNoResults() =>
        ClickTestWait.ForCondition(
            () => ReadResultRows().Count == 0,
            "ResultsDataGridView has no rows");

    /// <summary>Whether a row for this member name and member status is in the results.</summary>
    public bool HasResult(string name, string memberStatus) =>
        ReadResultRows().Any(row => row.Name == name && row.MemberStatus == memberStatus);

    private IReadOnlyList<(string Name, string MemberStatus)> ReadResultRows()
    {
        var grid = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("ResultsDataGridView"))?.AsDataGridView(),
            "ResultsDataGridView");

        var rows = new List<(string, string)>();
        foreach (var row in grid.Rows)
        {
            var cells = row.Cells;
            rows.Add((cells[0].Value, cells[1].Value));
        }

        return rows;
    }

    private Label FindStatusLabel() =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("StatusLabel"))?.AsLabel(),
            "StatusLabel");
}
