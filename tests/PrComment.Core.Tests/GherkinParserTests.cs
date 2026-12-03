using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="GherkinParser"/> alone, a pure function from the text of
/// a Spec's fenced ```gherkin block to a list of <see cref="Scenario"/>
/// records. Ticket 47 (Spec 40, "The pull request comment script ... is a
/// port of the portable half of beefcake's scripts, the Gherkin parser and
/// the matching"). Fixtures below are trimmed slices of Spec #40's own
/// Scenarios block, so a change here is checked against the real text CI
/// will actually read.
/// </summary>
[TestFixture]
public class GherkinParserTests
{
    private const string TwoScenarios = """
        Feature: Front desk check-in

          # Covers: AC1
          @Spec-40 @search @happy
          Scenario: AS-1 Search for a member
            Given the front desk app is open on 2026-01-15
            When the staff member searches for "lind"
            Then the results include "Anna Lindqvist" with the member status "Active"

          # Covers: AC2
          @Spec-40 @subscription @happy
          Scenario: AS-2 See a member's subscription status
            Given the front desk app is open on 2026-01-15
            And the staff member has searched for "Anna Lindqvist"
            When the staff member selects "Anna Lindqvist"
            Then the subscription status shows "Active"
        """;

    [Test]
    public void Parses_one_scenario_per_id_and_name_in_order()
    {
        var scenarios = GherkinParser.Parse(TwoScenarios);

        Assert.That(scenarios, Has.Count.EqualTo(2));
        Assert.That(scenarios[0].Id, Is.EqualTo("AS-1"));
        Assert.That(scenarios[0].Name, Is.EqualTo("Search for a member"));
        Assert.That(scenarios[1].Id, Is.EqualTo("AS-2"));
        Assert.That(scenarios[1].Name, Is.EqualTo("See a member's subscription status"));
    }

    [Test]
    public void A_scenario_with_one_step_per_keyword_keeps_the_step_text_without_the_keyword()
    {
        var scenarios = GherkinParser.Parse(TwoScenarios);
        var as1 = scenarios[0];

        Assert.That(as1.Given, Is.EqualTo(new[] { "the front desk app is open on 2026-01-15" }));
        Assert.That(as1.When, Is.EqualTo(new[] { "the staff member searches for \"lind\"" }));
        Assert.That(as1.Then, Is.EqualTo(new[] { "the results include \"Anna Lindqvist\" with the member status \"Active\"" }));
    }

    [Test]
    public void An_And_step_joins_the_keyword_section_it_follows()
    {
        var scenarios = GherkinParser.Parse(TwoScenarios);
        var as2 = scenarios[1];

        // "And the staff member has searched..." follows a Given, so it is
        // the second Given step, not a When or Then step.
        Assert.That(as2.Given, Is.EqualTo(new[]
        {
            "the front desk app is open on 2026-01-15",
            "the staff member has searched for \"Anna Lindqvist\"",
        }));
        Assert.That(as2.When, Is.EqualTo(new[] { "the staff member selects \"Anna Lindqvist\"" }));
    }

    [Test]
    public void Comment_and_tag_lines_are_ignored()
    {
        var scenarios = GherkinParser.Parse(TwoScenarios);

        // Neither "# Covers: AC1" nor "@Spec-40 @search @happy" produced a
        // phantom step or scenario.
        Assert.That(scenarios, Has.Count.EqualTo(2));
        Assert.That(scenarios[0].Given, Has.Count.EqualTo(1));
    }

    [Test]
    public void An_empty_gherkin_block_parses_to_no_scenarios()
    {
        var scenarios = GherkinParser.Parse("Feature: Nothing built yet\n");

        Assert.That(scenarios, Is.Empty);
    }

    [Test]
    public void TryExtractGherkinBlock_finds_the_fenced_block_in_a_full_issue_body()
    {
        var issueBody = "Some prose before.\n\n## Scenarios\n\n```gherkin\n" + TwoScenarios + "\n```\n\nSome prose after.";

        var found = GherkinParser.TryExtractGherkinBlock(issueBody, out var gherkinText);

        Assert.That(found, Is.True);
        Assert.That(gherkinText, Does.Contain("Scenario: AS-1"));
        Assert.That(gherkinText, Does.Not.Contain("Some prose"));
    }

    [Test]
    public void TryExtractGherkinBlock_returns_false_when_the_issue_has_no_gherkin_block()
    {
        var found = GherkinParser.TryExtractGherkinBlock("Just an ordinary ticket, no fenced block here.", out var gherkinText);

        Assert.That(found, Is.False);
        Assert.That(gherkinText, Is.Empty);
    }
}
