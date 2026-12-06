using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="CommentRenderer.Render"/> alone, a pure function from
/// scenario matches to the comment's Markdown text. Ticket 47: "One comment
/// per PR, found again and updated on each push (use a hidden marker)" and
/// "The comment lists every Scenario of the parent Spec: id, name,
/// Given/When/Then, result... and a link to the Evidence."
/// </summary>
[TestFixture]
public class CommentRendererTests
{
    private static readonly Scenario As1 = new(
        "AS-1",
        "Search for a member",
        new[] { "the front desk app is open on 2026-01-15" },
        new[] { "the staff member searches for \"lind\"" },
        new[] { "the results include \"Anna Lindqvist\" with the member status \"Active\"" });

    [Test]
    public void The_comment_always_carries_the_hidden_marker_for_this_Spec()
    {
        var comment = CommentRenderer.Render(40, Array.Empty<ScenarioMatch>(), evidenceUrl: null);

        Assert.That(comment, Does.Contain(CommentRenderer.MarkerFor(40)));
    }

    [Test]
    public void The_heading_names_the_acceptance_Scenarios_of_the_Spec()
    {
        var comment = CommentRenderer.Render(40, Array.Empty<ScenarioMatch>(), evidenceUrl: null);

        Assert.That(comment, Does.Contain("### Acceptance Scenarios (BDD) for Spec #40"));
    }

    [Test]
    public void Two_renders_for_the_same_Spec_carry_the_same_marker()
    {
        // This is what lets the GitHub glue find and update its own earlier
        // comment on a later push, instead of posting a new one every time.
        var first = CommentRenderer.Render(40, Array.Empty<ScenarioMatch>(), evidenceUrl: null);
        var second = CommentRenderer.Render(40, new[] { new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" }) }, evidenceUrl: "https://example.invalid/evidence");

        Assert.That(CommentRenderer.MarkerFor(40), Is.EqualTo(CommentRenderer.MarkerFor(40)));
        Assert.That(first, Does.Contain(CommentRenderer.MarkerFor(40)));
        Assert.That(second, Does.Contain(CommentRenderer.MarkerFor(40)));
    }

    [Test]
    public void A_passed_scenario_shows_its_id_name_Given_When_Then_and_an_evidence_link()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: "https://example.invalid/evidence");

        Assert.That(comment, Does.Contain("AS-1"));
        Assert.That(comment, Does.Contain("Search for a member"));
        Assert.That(comment, Does.Contain("Given the front desk app is open on 2026-01-15"));
        Assert.That(comment, Does.Contain("When the staff member searches for \"lind\""));
        Assert.That(comment, Does.Contain("Then the results include \"Anna Lindqvist\" with the member status \"Active\""));
        Assert.That(comment, Does.Contain("Passed"));
        Assert.That(comment, Does.Contain("https://example.invalid/evidence"));
    }

    [Test]
    public void A_failed_scenario_also_gets_an_evidence_link_so_the_reviewer_can_see_why()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Failed, new[] { "AS_1_Search_for_a_member" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: "https://example.invalid/evidence");

        Assert.That(comment, Does.Contain("Failed"));
        Assert.That(comment, Does.Contain("https://example.invalid/evidence"));
    }

    [Test]
    public void A_no_test_scenario_shows_no_test_and_no_evidence_link()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.NoTest, Array.Empty<string>());

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: "https://example.invalid/evidence");

        // The comment's header points to the evidence page (issue #69); the
        // Scenario's own row must still have no Evidence link.
        var row = comment.Split('\n').Single(line => line.Contains("AS-1"));
        Assert.That(row, Does.Contain("No test"));
        Assert.That(row, Does.Not.Contain("https://example.invalid/evidence"));
    }

    [Test]
    public void A_duplicate_scenario_names_both_tests_and_warns_the_check_fails()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Duplicate, new[] { "AS_1_First_test", "AS_1_Second_test" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: null);

        Assert.That(comment, Does.Contain("AS_1_First_test"));
        Assert.That(comment, Does.Contain("AS_1_Second_test"));
        Assert.That(comment, Does.Contain("Duplicate"));
    }

    [Test]
    public void With_no_evidence_url_a_passed_scenario_still_renders_without_a_dangling_link()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: null);

        Assert.That(comment, Does.Contain("Passed"));
        Assert.That(comment, Does.Not.Contain("[Evidence]()"));
    }

    // Issue #69: each row shows its Scenario's screenshot, read from the pull
    // request's evidence branch, and the comment points to the evidence page.

    [Test]
    public void A_scenario_with_a_screenshot_url_shows_the_screenshot_in_its_row()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: "https://example.invalid/evidence",
            screenshotUrl: m => "https://example.invalid/shots/AS_1_Search_for_a_member.png");

        Assert.That(comment, Does.Contain("<img src=\"https://example.invalid/shots/AS_1_Search_for_a_member.png\""));
        Assert.That(comment, Does.Contain("[Evidence](https://example.invalid/evidence)"));
    }

    [Test]
    public void A_scenario_with_no_test_gets_no_screenshot_even_when_urls_are_given()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.NoTest, Array.Empty<string>());
        var asked = 0;

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: null,
            screenshotUrl: m => { asked++; return "https://example.invalid/x.png"; });

        Assert.That(asked, Is.Zero);
        Assert.That(comment, Does.Not.Contain("<img"));
    }

    [Test]
    public void Without_screenshot_urls_no_row_has_an_image()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var comment = CommentRenderer.Render(40, new[] { match }, evidenceUrl: "https://example.invalid/evidence");

        Assert.That(comment, Does.Not.Contain("<img"));
    }

    [Test]
    public void With_an_evidence_url_the_comment_points_to_the_evidence_page_in_the_artifact()
    {
        var comment = CommentRenderer.Render(40, Array.Empty<ScenarioMatch>(), evidenceUrl: "https://example.invalid/evidence");

        Assert.That(comment, Does.Contain("evidence.html"));
        Assert.That(comment, Does.Contain("https://example.invalid/evidence"));
    }
}
