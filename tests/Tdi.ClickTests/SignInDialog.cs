using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Input;
using FlaUI.Core.WindowsAPI;
using FrontDesk.ClickTests.Shared;

namespace Tdi.ClickTests;

/// <summary>
/// Page object for TDI's "Get Started" dialog, the Sign In page. TDI sets
/// no stable AutomationIds (every id is a window handle, new on every start),
/// so its elements are found by their visible text, and the email box by
/// where it sits: the element right after the "Email:" label. Its buttons
/// and text box show up as Pane in UI Automation, not as Button and Edit.
/// </summary>
public sealed class SignInDialog
{
    public const string WindowName = "Get Started";

    private readonly Window _dialog;
    private readonly AutomationBase _automation;

    public SignInDialog(Window dialog, AutomationBase automation)
    {
        _dialog = dialog;
        _automation = automation;
    }

    public bool ShowsText(string text) =>
        _dialog.FindFirstDescendant(cf => cf.ByName(text)) is not null;

    public bool SignInCanBeClicked => ByName("Sign in").IsEnabled;

    /// <summary>Its UI Automation name is "&lt; Next"; the screen shows "Next &gt;".</summary>
    public bool NextCanBeClicked => ByName("< Next").IsEnabled;

    public void TypeEmail(string email)
    {
        FocusEmailBox();
        Keyboard.Type(email);
    }

    public void ClearEmail()
    {
        FocusEmailBox();
        Keyboard.TypeSimultaneously(VirtualKeyShort.CONTROL, VirtualKeyShort.KEY_A);
        Keyboard.Type(VirtualKeyShort.BACK);
    }

    /// <summary>
    /// Brings the dialog to the front and clicks the email box, then checks
    /// that it has the keyboard focus before anything is typed. Found live:
    /// UI Automation's SetFocus alone left the focus in another window, and
    /// the keys went there.
    /// </summary>
    private void FocusEmailBox()
    {
        var emailBox = EmailBox();
        _dialog.SetForeground();
        emailBox.Click();
        ClickTestWait.ForCondition(
            () => _automation.FocusedElement() is { } focused && focused.Equals(emailBox),
            "the email box has the keyboard focus");
    }

    private AutomationElement EmailBox()
    {
        var label = ByName("Email:");
        var walker = _automation.TreeWalkerFactory.GetControlViewWalker();
        return walker.GetNextSibling(label)
            ?? throw new InvalidOperationException("No element after the \"Email:\" label.");
    }

    private AutomationElement ByName(string name) =>
        ClickTestWait.ForElement(() => _dialog.FindFirstDescendant(cf => cf.ByName(name)), $"(name) {name}");
}
