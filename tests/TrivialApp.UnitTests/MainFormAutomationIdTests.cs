using NUnit.Framework;

namespace TrivialApp.UnitTests;

/// <summary>
/// Applies the AutomationId rules (ticket 31) to the trivial app's real
/// window. Needs no Desktop session: it only walks the in-memory control
/// tree, so it runs with the other unit tests.
/// </summary>
[TestFixture]
public class MainFormAutomationIdTests
{
    [Test]
    public void MainForm_has_no_automation_id_violations()
    {
        using var form = new MainForm();

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Is.Empty, () => string.Join(Environment.NewLine, violations));
    }
}
