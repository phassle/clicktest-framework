using ClickTests.Shared;
using FlaUI.Core.AutomationElements;

namespace {{APP}}.ClickTests;

/// <summary>
/// The page object for the app's main window: the only place that knows its
/// AutomationIds and calls FlaUI. The tests call what a user does and sees.
/// </summary>
public sealed class MainWindowPage
{
    // FILL IN: the AutomationIds the Scenarios need, from
    // ./clicktest explore tree (the click-test skill). For example:
    // private const string SearchTextBoxId = "SearchTextBox";

    private readonly Window _window;

    public MainWindowPage(Window window) => _window = window;

    // FILL IN: what a user does and sees, in their terms. For example:
    //
    // public void SearchFor(string text) =>
    //     Find(SearchTextBoxId).AsTextBox().Text = text;
    //
    // public void WaitForStatus(string text)
    // {
    //     var label = Find(StatusLabelId);
    //     ClickTestWait.ForCondition(() => label.Name == text, $"the status shows \"{text}\"");
    // }

    private AutomationElement Find(string automationId) =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId(automationId)),
            automationId);
}
