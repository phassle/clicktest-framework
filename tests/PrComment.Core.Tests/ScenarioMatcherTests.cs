using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="ScenarioMatcher.Match"/> alone -- the binding rule from
/// ticket 29: "A Click test carries the category Spec-&lt;n&gt;, and its
/// method name starts with the Scenario id... CI matches on the category
/// and the id prefix only... Exactly one test per Scenario. A Scenario with
/// no test shows as 'no test' in the PR comment. Two tests for one Scenario
/// fail the check." This is the ticket's own required seam: "The Gherkin
/// parser and the matching have unit tests, including the 'no test' and
/// duplicate cases" (ticket 47, AC6). Categories are supplied separately
/// (as <see cref="ClickTestCategoryReader"/> would produce them), not
/// embedded in <see cref="TrxTestResult"/>, since a real TRX carries none.
/// </summary>
[TestFixture]
public class ScenarioMatcherTests
{
    private static readonly Scenario As1 = new("AS-1", "Search for a member", Array.Empty<string>(), Array.Empty<string>(), Array.Empty<string>());
    private static readonly Scenario As2 = new("AS-2", "See a member's subscription status", Array.Empty<string>(), Array.Empty<string>(), Array.Empty<string>());
    private static readonly Scenario As10 = new("AS-10", "A member with a frozen subscription is denied", Array.Empty<string>(), Array.Empty<string>(), Array.Empty<string>());

    private const string Category = "Spec-40";

    private static Dictionary<string, IReadOnlyList<string>> CategoriesFor(params (string Method, string[] Categories)[] entries) =>
        entries.ToDictionary(e => e.Method, e => (IReadOnlyList<string>)e.Categories);

    [Test]
    public void A_scenario_with_one_matching_test_in_category_reports_that_tests_outcome()
    {
        var tests = new[] { new TrxTestResult("AS_1_Search_for_a_member", "Passed") };
        var categories = CategoriesFor(("AS_1_Search_for_a_member", new[] { Category }));

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, categories, Category);

        Assert.That(matches.Single().Kind, Is.EqualTo(ScenarioResultKind.Passed));
    }

    [Test]
    public void A_failed_test_reports_the_scenario_as_failed()
    {
        var tests = new[] { new TrxTestResult("AS_1_Search_for_a_member", "Failed") };
        var categories = CategoriesFor(("AS_1_Search_for_a_member", new[] { Category }));

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, categories, Category);

        Assert.That(matches.Single().Kind, Is.EqualTo(ScenarioResultKind.Failed));
    }

    [Test]
    public void A_scenario_with_no_matching_test_shows_as_no_test()
    {
        var matches = ScenarioMatcher.Match(new[] { As1, As2 }, Array.Empty<TrxTestResult>(), CategoriesFor(), Category);

        Assert.That(matches, Has.All.Matches<ScenarioMatch>(m => m.Kind == ScenarioResultKind.NoTest));
    }

    [Test]
    public void A_test_in_a_different_Spec_category_does_not_count_as_a_match()
    {
        var tests = new[] { new TrxTestResult("AS_1_Search_for_a_member", "Passed") };
        var categories = CategoriesFor(("AS_1_Search_for_a_member", new[] { "Spec-99" }));

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, categories, Category);

        Assert.That(matches.Single().Kind, Is.EqualTo(ScenarioResultKind.NoTest));
    }

    [Test]
    public void A_test_with_no_known_category_does_not_count_as_a_match()
    {
        // A test result whose method name never appeared in the Click test
        // source files ClickTestCategoryReader scanned (e.g. a stale TRX
        // from a renamed test).
        var tests = new[] { new TrxTestResult("AS_1_Search_for_a_member", "Passed") };

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, CategoriesFor(), Category);

        Assert.That(matches.Single().Kind, Is.EqualTo(ScenarioResultKind.NoTest));
    }

    [Test]
    public void Two_tests_claiming_one_scenario_is_a_duplicate()
    {
        var tests = new[]
        {
            new TrxTestResult("AS_1_Search_for_a_member", "Passed"),
            new TrxTestResult("AS_1_Search_again_for_a_member", "Passed"),
        };
        var categories = CategoriesFor(
            ("AS_1_Search_for_a_member", new[] { Category }),
            ("AS_1_Search_again_for_a_member", new[] { Category }));

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, categories, Category);

        var match = matches.Single();
        Assert.That(match.Kind, Is.EqualTo(ScenarioResultKind.Duplicate));
        Assert.That(match.MatchedTestNames, Is.EquivalentTo(new[] { "AS_1_Search_for_a_member", "AS_1_Search_again_for_a_member" }));
    }

    [Test]
    public void Matching_is_by_id_prefix_only_the_rest_of_the_name_is_for_the_reader()
    {
        // Ticket 29: "CI matches on the category and the id prefix only."
        var tests = new[] { new TrxTestResult("AS_1_Whatever_words_come_after_the_id", "Passed") };
        var categories = CategoriesFor(("AS_1_Whatever_words_come_after_the_id", new[] { Category }));

        var matches = ScenarioMatcher.Match(new[] { As1 }, tests, categories, Category);

        Assert.That(matches.Single().Kind, Is.EqualTo(ScenarioResultKind.Passed));
    }

    [Test]
    public void A_two_digit_scenario_id_does_not_collide_with_a_one_digit_prefix()
    {
        // AS-10's test method starts with "AS_10_", which must not also be
        // read as a match for AS-1's prefix "AS_1_".
        var tests = new[] { new TrxTestResult("AS_10_A_member_with_a_frozen_subscription_is_denied", "Passed") };
        var categories = CategoriesFor(("AS_10_A_member_with_a_frozen_subscription_is_denied", new[] { Category }));

        var matches = ScenarioMatcher.Match(new[] { As1, As10 }, tests, categories, Category);

        var as1Match = matches.Single(m => m.Scenario.Id == "AS-1");
        var as10Match = matches.Single(m => m.Scenario.Id == "AS-10");
        Assert.That(as1Match.Kind, Is.EqualTo(ScenarioResultKind.NoTest));
        Assert.That(as10Match.Kind, Is.EqualTo(ScenarioResultKind.Passed));
    }

    [Test]
    public void Results_are_returned_in_the_same_order_as_the_scenarios_were_given()
    {
        var matches = ScenarioMatcher.Match(new[] { As2, As1 }, Array.Empty<TrxTestResult>(), CategoriesFor(), Category);

        Assert.That(matches.Select(m => m.Scenario.Id), Is.EqualTo(new[] { "AS-2", "AS-1" }));
    }
}
