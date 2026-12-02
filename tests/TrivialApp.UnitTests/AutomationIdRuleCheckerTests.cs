using NUnit.Framework;

namespace TrivialApp.UnitTests;

/// <summary>
/// Tests the rule checker itself, independent of any real app form, so the
/// rules in ticket 31 are pinned down before they are applied to MainForm.
/// </summary>
[TestFixture]
public class AutomationIdRuleCheckerTests
{
    [Test]
    public void A_form_with_a_default_window_name_is_a_violation()
    {
        using var form = new Form(); // Name defaults to "" when built in code.

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Has.One.Matches<string>(v => v.Contains("Window") && v.Contains("Form")));
    }

    [Test]
    public void A_button_with_a_designer_default_name_is_a_violation()
    {
        using var form = new Form { Name = "TestForm" };
        var button = new Button { Name = "button1" };
        form.Controls.Add(button);

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Has.One.Matches<string>(v => v.Contains("button1")));
    }

    [Test]
    public void An_empty_button_name_is_a_violation()
    {
        using var form = new Form { Name = "TestForm" };
        var button = new Button { Name = string.Empty };
        form.Controls.Add(button);

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Has.One.Matches<string>(v => v.Contains("unnamed Button")));
    }

    [Test]
    public void Two_controls_sharing_a_name_in_one_form_is_a_violation()
    {
        using var form = new Form { Name = "TestForm" };
        form.Controls.Add(new Button { Name = "SameName" });
        form.Controls.Add(new Label { Name = "SameName" });

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Has.One.Matches<string>(v => v.Contains("SameName")));
    }

    [Test]
    public void A_properly_named_button_and_label_have_no_violations()
    {
        using var form = new Form { Name = "TestForm" };
        form.Controls.Add(new Button { Name = "SearchButton" });
        form.Controls.Add(new Label { Name = "ResultLabel" });

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Is.Empty);
    }

    [Test]
    public void A_label_marked_as_a_caption_is_exempt()
    {
        using var form = new Form { Name = "TestForm" };
        form.Controls.Add(new Label { Name = string.Empty, Text = "Name:", Tag = "caption" });

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Is.Empty);
    }

    [Test]
    public void A_violation_inside_a_nested_container_is_found()
    {
        using var form = new Form { Name = "TestForm" };
        var panel = new Panel { Name = "HostPanel" };
        panel.Controls.Add(new Button { Name = "button1" });
        form.Controls.Add(panel);

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Has.One.Matches<string>(v => v.Contains("button1")));
    }
}
