using FlaUI.Core.AutomationElements;
using TrivialApp.ClickTests.Shared;

namespace TrivialApp.ClickTests;

/// <summary>
/// The page object for the trivial app's one window (ticket 34): the only
/// place that knows its AutomationId values and calls FlaUI. Offers what a
/// user can do and see, in the user's terms.
/// </summary>
public sealed class TrivialAppWindow
{
    private readonly Window _window;

    public TrivialAppWindow(Window window)
    {
        _window = window;
    }

    /// <summary>The text the result label currently shows.</summary>
    public string ResultText => FindResultLabel().Text;

    /// <summary>Invokes the button through its UI Automation Invoke pattern.</summary>
    public void ClickTheButton()
    {
        var button = ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("ClickMeButton"))?.AsButton(),
            "ClickMeButton");

        button.Invoke();
    }

    /// <summary>Waits for the result label to show the given text.</summary>
    public void WaitForResultText(string expected)
    {
        ClickTestWait.ForCondition(
            () => FindResultLabel().Text == expected,
            $"ResultLabel text == \"{expected}\"");
    }

    private Label FindResultLabel() =>
        ClickTestWait.ForElement(
            () => _window.FindFirstDescendant(cf => cf.ByAutomationId("ResultLabel"))?.AsLabel(),
            "ResultLabel");
}
