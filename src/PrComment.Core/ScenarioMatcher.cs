namespace PrComment.Core;

/// <summary>
/// Binds each Scenario to its Click test, per ticket 29: "A Click test
/// carries the category Spec-&lt;n&gt;, and its method name starts with the
/// Scenario id... CI matches on the category and the id prefix only...
/// Exactly one test per Scenario. A Scenario with no test shows as 'no
/// test'. Two tests for one Scenario fail the check." The category comes
/// from <see cref="ClickTestCategoryReader"/> (the source files), not from
/// <paramref name="testResults"/> itself -- a real TRX carries no category
/// information at all; see <see cref="TrxReader"/>.
/// </summary>
public static class ScenarioMatcher
{
    /// <summary>
    /// Matches each of <paramref name="scenarios"/> (in the order given) to
    /// the tests whose <see cref="ClickTestCategoryReader"/> categories
    /// contain <paramref name="category"/> (e.g. <c>"Spec-40"</c>) and whose
    /// method name starts with the Scenario's id, with hyphens turned to
    /// underscores and a trailing underscore (<c>AS-1</c> -&gt; <c>AS_1_</c>)
    /// -- the trailing underscore is what stops <c>AS-1</c>'s prefix from
    /// also matching an <c>AS-10</c> test.
    /// </summary>
    public static IReadOnlyList<ScenarioMatch> Match(
        IReadOnlyList<Scenario> scenarios,
        IReadOnlyList<TrxTestResult> testResults,
        IReadOnlyDictionary<string, IReadOnlyList<string>> testCategories,
        string category)
    {
        var inCategory = testResults
            .Where(t => testCategories.TryGetValue(t.MethodName, out var categories) && categories.Contains(category))
            .ToList();

        var matches = new List<ScenarioMatch>();
        foreach (var scenario in scenarios)
        {
            var prefix = scenario.Id.Replace('-', '_') + "_";
            var matching = inCategory
                .Where(t => t.MethodName.StartsWith(prefix, StringComparison.Ordinal))
                .ToList();

            var kind = matching.Count switch
            {
                0 => ScenarioResultKind.NoTest,
                1 => matching[0].Passed ? ScenarioResultKind.Passed : ScenarioResultKind.Failed,
                _ => ScenarioResultKind.Duplicate,
            };

            matches.Add(new ScenarioMatch(scenario, kind, matching.Select(t => t.MethodName).ToList()));
        }

        return matches;
    }
}
