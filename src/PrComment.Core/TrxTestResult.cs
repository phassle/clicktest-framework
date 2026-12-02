namespace PrComment.Core;

/// <summary>
/// One test result read out of a TRX report (docs/run-command.md, "Evidence":
/// <c>test-results.trx</c>). <see cref="MethodName"/> is the bare method
/// name (e.g. <c>AS_1_Search_for_a_member</c>), which is what
/// <see cref="ScenarioMatcher"/> matches a Scenario id's prefix against
/// (ticket 29: "CI matches on the category and the id prefix only").
/// </summary>
public sealed record TrxTestResult(string MethodName, string Outcome, IReadOnlyList<string> Categories)
{
    public bool Passed => string.Equals(Outcome, "Passed", StringComparison.OrdinalIgnoreCase);
}
