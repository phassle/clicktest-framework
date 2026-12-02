using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.UnitTests;

/// <summary>
/// Applies the AutomationId rules (ticket 31) to the front desk app's real
/// window. Needs no Desktop session: it only walks the in-memory control
/// tree, so it runs with the other unit tests (Spec 40 acceptance
/// criterion: "A unit test creates each form and fails on an empty, default
/// or duplicate control name.").
/// </summary>
[TestFixture]
public class FrontDeskFormAutomationIdTests
{
    [Test]
    public void FrontDeskForm_has_no_automation_id_violations()
    {
        // The repository's own database path is never opened by this test:
        // FrontDeskForm's constructor only builds controls, it does not
        // query the database until a search is performed.
        var repository = new MemberRepository("unused.db");
        using var form = new FrontDeskForm(repository, new FixedClock(new DateOnly(2026, 1, 15)));

        var violations = AutomationIdRuleChecker.FindViolations(form);

        Assert.That(violations, Is.Empty, () => string.Join(Environment.NewLine, violations));
    }
}
