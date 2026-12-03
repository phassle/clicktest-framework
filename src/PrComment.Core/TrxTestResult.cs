namespace PrComment.Core;

/// <summary>
/// One test result read out of a TRX report (docs/run-command.md, "Evidence":
/// <c>test-results.trx</c>). <see cref="MethodName"/> is the bare method
/// name (e.g. <c>AS_1_Search_for_a_member</c>), which is what
/// <see cref="ScenarioMatcher"/> matches a Scenario id's prefix against
/// (ticket 29: "CI matches on the category and the id prefix only"). No
/// category here: a TRX a real hosted runner produces carries none of
/// NUnit's [Category] attributes at all (checked live while building
/// ticket 47 -- see docs/adr/0008-pr-comment-per-scenario.md), so the
/// category half of the binding comes from <see cref="ClickTestCategoryReader"/>
/// instead, over the Click test source files.
/// </summary>
public sealed record TrxTestResult(string MethodName, string Outcome)
{
    public bool Passed => string.Equals(Outcome, "Passed", StringComparison.OrdinalIgnoreCase);
}
