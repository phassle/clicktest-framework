namespace TrivialApp;

/// <summary>
/// The trivial app's only window. Proves the inner/outer loop before the
/// front desk app replaces it (see Spec 40, step 1 of the build order).
/// </summary>
public sealed class MainForm : Form
{
    /// <summary>Text shown before the button has been clicked.</summary>
    public const string NotClickedText = "Not clicked";

    /// <summary>Text shown after the button has been clicked.</summary>
    public const string ClickedText = "Clicked";

    /// <summary>
    /// The only button. Its AutomationId follows Spec 40's AutomationId
    /// conventions (ticket 31): &lt;Purpose&gt;&lt;ControlType&gt; in PascalCase.
    /// In WinForms, AutomationId is the control's Name.
    /// </summary>
    public Button ClickMeButton { get; }

    /// <summary>The label a click updates. Shows data, so it carries an AutomationId.</summary>
    public Label ResultLabel { get; }

    public MainForm()
    {
        Name = "MainForm";
        Text = "Trivial App";

        ResultLabel = new Label
        {
            Name = "ResultLabel",
            Text = NotClickedText,
            Location = new Point(20, 60),
            AutoSize = true,
        };

        ClickMeButton = new Button
        {
            Name = "ClickMeButton",
            Text = "Click me",
            Location = new Point(20, 20),
            AutoSize = true,
        };
        ClickMeButton.Click += (_, _) => ResultLabel.Text = ClickedText;

        Controls.Add(ClickMeButton);
        Controls.Add(ResultLabel);
    }
}
