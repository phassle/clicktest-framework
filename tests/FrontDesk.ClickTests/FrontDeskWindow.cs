using FlaUI.Core.AutomationElements;
using FrontDesk.ClickTests.Shared;

namespace FrontDesk.ClickTests;

/// <summary>
/// The page object for the front desk app's main window (ticket 34): the
/// only place that knows its AutomationId values and calls FlaUI. Offers
/// what a user can do and see, in the user's terms -- AC1's search (ticket
/// 46) and AC2's subscription status (ticket 49).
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

    /// <summary>
    /// Selects the result row for this member name, as a staff member would
    /// click it, so that the subscription status label updates for them
    /// (AC2: "the staff member selects ..."). Rows carry no AutomationId of
    /// their own (ticket 31: found by content), so this finds the row by
    /// its Name cell's text and acts on that cell through the Invoke
    /// pattern -- confirmed live against the real Target while building
    /// this ticket that a DataGridView cell's InvokePattern both works
    /// (unlike a click simulated at screen coordinates, which ADR 0009
    /// found unreliable when the app's window is not the foreground
    /// window) and sets the grid's CurrentCell, which is what drives the
    /// subscription status label (see FrontDeskForm.ShowSubscriptionStatusForSelection).
    /// </summary>
    public void SelectMember(string name)
    {
        var grid = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("ResultsDataGridView"))?.AsDataGridView(),
            "ResultsDataGridView");

        DataGridViewRow? matchingRow = null;
        foreach (var row in grid.Rows)
        {
            if (row.Cells[0].Value == name)
            {
                matchingRow = row;
                break;
            }
        }

        if (matchingRow is null)
        {
            throw new InvalidOperationException($"No result row for \"{name}\" was found to select.");
        }

        var nameCell = matchingRow.Cells[0];
        var invokePattern = nameCell.Patterns.Invoke.PatternOrDefault
            ?? throw new InvalidOperationException($"The result row for \"{name}\" does not support the Invoke pattern.");
        invokePattern.Invoke();
    }

    /// <summary>The subscription status the label currently shows for the selected member (AC2: "the subscription status shows ...").</summary>
    public string SubscriptionStatusText => FindSubscriptionStatusLabel().Text;

    /// <summary>Waits for the subscription status label to show the given text.</summary>
    public void WaitForSubscriptionStatus(string expected) =>
        ClickTestWait.ForCondition(
            () => FindSubscriptionStatusLabel().Text == expected,
            $"SubscriptionStatusLabel text == \"{expected}\"");

    private Label FindSubscriptionStatusLabel() =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("SubscriptionStatusLabel"))?.AsLabel(),
            "SubscriptionStatusLabel");

    /// <summary>Clicks Check in for the currently selected member, as a staff member would (AC3: "the staff member checks the member in").</summary>
    public void CheckIn()
    {
        var button = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("CheckInButton"))?.AsButton(),
            "CheckInButton");
        button.Invoke();
    }

    /// <summary>The text the check-in result label currently shows ("Checked in", "Check-in denied: ...", or "Already checked in today").</summary>
    public string CheckInStatusText => FindCheckInStatusLabel().Text;

    /// <summary>Waits for the check-in result label to show the given text.</summary>
    public void WaitForCheckInStatus(string expected) =>
        ClickTestWait.ForCondition(
            () => FindCheckInStatusLabel().Text == expected,
            $"CheckInStatusLabel text == \"{expected}\"");

    /// <summary>The date (yyyy-MM-dd) the last check-in label currently shows for the selected member (AC3's Scenario: "the last check-in for ... shows ...").</summary>
    public string LastCheckInText => FindLastCheckInLabel().Text;

    /// <summary>Waits for the last check-in label to show the given date.</summary>
    public void WaitForLastCheckIn(string expected) =>
        ClickTestWait.ForCondition(
            () => FindLastCheckInLabel().Text == expected,
            $"LastCheckInLabel text == \"{expected}\"");

    private Label FindCheckInStatusLabel() =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("CheckInStatusLabel"))?.AsLabel(),
            "CheckInStatusLabel");

    private Label FindLastCheckInLabel() =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("LastCheckInLabel"))?.AsLabel(),
            "LastCheckInLabel");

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
