using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="EvidencePageRenderer.Render"/> alone, a pure function from
/// scenario matches to one self-contained HTML page. The reviewer reads every
/// Scenario's Given/When/Then beside the screenshot its Click test left, in
/// the Evidence of every pull request (issue #69). The caller supplies each
/// screenshot's image source (a data URI in CI), so this needs no file system.
/// </summary>
[TestFixture]
public class EvidencePageRendererTests
{
    private static readonly Scenario As1 = new(
        "AS-1",
        "Search for a member",
        new[] { "the front desk app is open on 2026-01-15" },
        new[] { "the staff member searches for \"lind\"" },
        new[] { "the results include \"Anna Lindqvist\" with the member status \"Active\"" });

    private static readonly Scenario As3 = new(
        "AS-3",
        "Check in a member",
        new[] { "the front desk app is open on 2026-01-15", "the staff member has selected \"Anna Lindqvist\"" },
        new[] { "the staff member checks the member in" },
        new[] { "the app shows \"Checked in\"", "the last check-in for \"Anna Lindqvist\" shows \"2026-01-15\"" });

    private static readonly EvidencePageInfo Info = new(40, "Run 20261206T204012Z-032ee76-0ge5");

    private static string? NoScreenshots(string methodName) => null;

    [Test]
    public void The_page_names_the_Spec_and_the_run()
    {
        var page = EvidencePageRenderer.Render(Info, Array.Empty<ScenarioMatch>(), NoScreenshots);

        Assert.That(page, Does.StartWith("<!DOCTYPE html>"));
        Assert.That(page, Does.Contain("<h1>Acceptance Scenarios (BDD) for Spec #40</h1>"));
        Assert.That(page, Does.Contain("Run 20261206T204012Z-032ee76-0ge5"));
    }

    [Test]
    public void Every_Scenario_shows_its_id_name_and_each_step_with_its_keyword()
    {
        var match = new ScenarioMatch(As3, ScenarioResultKind.Passed, new[] { "AS_3_Check_in_a_member" });

        var page = EvidencePageRenderer.Render(Info, new[] { match }, NoScreenshots);

        Assert.That(page, Does.Contain("AS-3"));
        Assert.That(page, Does.Contain("Check in a member"));
        Assert.That(page, Does.Contain("Given</b> the front desk app is open on 2026-01-15"));
        Assert.That(page, Does.Contain("And</b> the staff member has selected &quot;Anna Lindqvist&quot;"));
        Assert.That(page, Does.Contain("When</b> the staff member checks the member in"));
        Assert.That(page, Does.Contain("Then</b> the app shows &quot;Checked in&quot;"));
        Assert.That(page, Does.Contain("And</b> the last check-in for &quot;Anna Lindqvist&quot; shows &quot;2026-01-15&quot;"));
    }

    [Test]
    public void A_passed_Scenario_shows_its_screenshot_from_the_source_it_is_given()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var page = EvidencePageRenderer.Render(Info, new[] { match },
            name => name == "AS_1_Search_for_a_member" ? "data:image/png;base64,AAAA" : null);

        Assert.That(page, Does.Contain("Passed"));
        Assert.That(page, Does.Contain("<img src=\"data:image/png;base64,AAAA\""));
    }

    [Test]
    public void A_failed_Scenario_says_so_and_still_shows_its_screenshot()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Failed, new[] { "AS_1_Search_for_a_member" });

        var page = EvidencePageRenderer.Render(Info, new[] { match }, _ => "data:image/png;base64,BBBB");

        Assert.That(page, Does.Contain("Failed"));
        Assert.That(page, Does.Contain("data:image/png;base64,BBBB"));
    }

    [Test]
    public void A_Scenario_whose_test_left_no_screenshot_says_so()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var page = EvidencePageRenderer.Render(Info, new[] { match }, NoScreenshots);

        Assert.That(page, Does.Contain("No screenshot"));
        Assert.That(page, Does.Not.Contain("<img"));
    }

    [Test]
    public void A_Scenario_with_no_test_shows_no_test_and_asks_for_no_screenshot()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.NoTest, Array.Empty<string>());
        var asked = new List<string>();

        var page = EvidencePageRenderer.Render(Info, new[] { match }, name => { asked.Add(name); return "x"; });

        Assert.That(page, Does.Contain("No test"));
        Assert.That(asked, Is.Empty);
        Assert.That(page, Does.Not.Contain("<img"));
    }

    [Test]
    public void A_Scenario_with_two_tests_shows_both_names_and_no_screenshot()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Duplicate,
            new[] { "AS_1_Search_for_a_member", "AS_1_Search_again" });

        var page = EvidencePageRenderer.Render(Info, new[] { match }, _ => "data:image/png;base64,CCCC");

        Assert.That(page, Does.Contain("Duplicate"));
        Assert.That(page, Does.Contain("AS_1_Search_for_a_member"));
        Assert.That(page, Does.Contain("AS_1_Search_again"));
        Assert.That(page, Does.Not.Contain("<img"));
    }

    [Test]
    public void The_summary_counts_the_passed_Scenarios_out_of_all_of_them()
    {
        var matches = new[]
        {
            new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" }),
            new ScenarioMatch(As3, ScenarioResultKind.Failed, new[] { "AS_3_Check_in_a_member" }),
        };

        var page = EvidencePageRenderer.Render(Info, matches, NoScreenshots);

        Assert.That(page, Does.Contain("1 of 2 Scenarios passed"));
    }

    [Test]
    public void Text_from_the_Spec_and_the_run_is_escaped_never_markup()
    {
        var hostile = new Scenario("AS-9", "<script>alert(1)</script>",
            new[] { "a & b" }, new[] { "x < y" }, new[] { "y > z" });
        var match = new ScenarioMatch(hostile, ScenarioResultKind.Passed, new[] { "AS_9_x" });

        var page = EvidencePageRenderer.Render(new EvidencePageInfo(40, "<b>run</b>"), new[] { match }, NoScreenshots);

        Assert.That(page, Does.Not.Contain("<script>alert(1)</script>"));
        Assert.That(page, Does.Contain("&lt;script&gt;alert(1)&lt;/script&gt;"));
        Assert.That(page, Does.Contain("a &amp; b"));
        Assert.That(page, Does.Contain("x &lt; y"));
        Assert.That(page, Does.Contain("&lt;b&gt;run&lt;/b&gt;"));
    }

    [Test]
    public void An_image_source_is_escaped_as_an_attribute()
    {
        var match = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });

        var page = EvidencePageRenderer.Render(Info, new[] { match }, _ => "x\" onerror=\"alert(1)");

        Assert.That(page, Does.Not.Contain("onerror=\"alert(1)"));
        Assert.That(page, Does.Contain("x&quot; onerror=&quot;alert(1)"));
    }

    [Test]
    public void The_screenshot_file_of_a_single_test_is_its_method_name_as_png()
    {
        var single = new ScenarioMatch(As1, ScenarioResultKind.Passed, new[] { "AS_1_Search_for_a_member" });
        var none = new ScenarioMatch(As1, ScenarioResultKind.NoTest, Array.Empty<string>());
        var two = new ScenarioMatch(As1, ScenarioResultKind.Duplicate, new[] { "AS_1_a", "AS_1_b" });

        Assert.That(EvidencePageRenderer.ScreenshotFileName(single), Is.EqualTo("AS_1_Search_for_a_member.png"));
        Assert.That(EvidencePageRenderer.ScreenshotFileName(none), Is.Null);
        Assert.That(EvidencePageRenderer.ScreenshotFileName(two), Is.Null);
    }
}
