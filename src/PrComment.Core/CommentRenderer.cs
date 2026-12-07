using System.Text;

namespace PrComment.Core;

/// <summary>
/// Renders the PR comment's Markdown (ticket 47): "The comment lists every
/// Scenario of the parent Spec: id, name, Given/When/Then, result... and a
/// link to the Evidence. One comment per PR, found again and updated on
/// each push (use a hidden marker)." The hidden marker is an HTML comment
/// on its own first line, which GitHub renders as nothing, so
/// <see cref="GitHubClient"/> (in the PrComment console app, not unit
/// tested here) can find this repo's own earlier comment on the PR by a
/// plain text search.
/// </summary>
public static class CommentRenderer
{
    /// <summary>
    /// What every report comment's marker starts with. The PR's one comment
    /// is found by this prefix, so a no-Spec comment replaces an earlier
    /// Scenario table, and a Scenario table replaces an earlier no-Spec
    /// comment, instead of the PR collecting both.
    /// </summary>
    public const string MarkerPrefix = "<!-- clicktest-scenario-report:";

    public static string MarkerFor(int specNumber) => $"{MarkerPrefix} spec-{specNumber} -->";

    public const string NoSpecMarker = MarkerPrefix + " no-spec -->";

    /// <summary>
    /// Why a pull request has no Scenario results, and how to give it some.
    /// One line: PrComment prints it as is, and the no-Spec comment carries it.
    /// </summary>
    public const string NoSpecMessage =
        "No Spec is linked to this pull request, so there are no Scenario results. " +
        "To link one, mention the Spec or one of its tickets as #N in the pull request's title or body.";

    /// <summary>
    /// The comment for a pull request that touches no Spec (docs, cleanup,
    /// infra): no Scenario table, the Click test totals when there is a test
    /// report, and the Evidence link when there is one.
    /// </summary>
    public static string RenderNoSpec(IReadOnlyList<TrxTestResult>? testResults, string? evidenceUrl)
    {
        var builder = new StringBuilder();
        builder.AppendLine(NoSpecMarker);
        builder.AppendLine("### Click test results");
        builder.AppendLine();
        builder.AppendLine(NoSpecMessage);

        var details = new List<string>();
        if (testResults is not null)
        {
            var passed = testResults.Count(r => r.Passed);
            var failed = testResults.Count(r => string.Equals(r.Outcome, "Failed", StringComparison.OrdinalIgnoreCase));
            details.Add($"Click tests: {passed} passed, {failed} failed.");
        }

        if (!string.IsNullOrEmpty(evidenceUrl))
        {
            details.Add($"[Evidence]({evidenceUrl})");
        }

        if (details.Count > 0)
        {
            builder.AppendLine();
            builder.AppendLine(string.Join(" ", details));
        }

        return builder.ToString();
    }

    /// <param name="screenshotUrl">
    /// Issue #69: where each Scenario's screenshot can be read from (the pull
    /// request's evidence branch). Null, or a null result, shows no image.
    /// Asked only for a Scenario with exactly one test.
    /// </param>
    public static string Render(
        int specNumber,
        IReadOnlyList<ScenarioMatch> matches,
        string? evidenceUrl,
        Func<ScenarioMatch, string?>? screenshotUrl = null)
    {
        var builder = new StringBuilder();
        builder.AppendLine(MarkerFor(specNumber));
        builder.AppendLine($"### Acceptance Scenarios (BDD) for Spec #{specNumber}");
        builder.AppendLine();

        if (!string.IsNullOrEmpty(evidenceUrl))
        {
            builder.AppendLine(
                $"Every Scenario with its screenshot, on one page: `evidence.html` in the [Evidence artifact]({evidenceUrl}).");
            builder.AppendLine();
        }

        var duplicateCount = matches.Count(m => m.Kind == ScenarioResultKind.Duplicate);
        if (duplicateCount > 0)
        {
            builder.AppendLine(
                $"**{duplicateCount} Scenario(s) have more than one Click test.** " +
                "Exactly one test per Scenario is required (see the rows marked \"Duplicate\" below); this fails the check.");
            builder.AppendLine();
        }

        builder.AppendLine("| Scenario | Given/When/Then | Result | Evidence |");
        builder.AppendLine("|---|---|---|---|");

        foreach (var match in matches)
        {
            builder.AppendLine(RenderRow(match, evidenceUrl, screenshotUrl));
        }

        return builder.ToString();
    }

    private static string RenderRow(ScenarioMatch match, string? evidenceUrl, Func<ScenarioMatch, string?>? screenshotUrl)
    {
        var scenario = match.Scenario;
        var idAndName = $"**{Escape(scenario.Id)}** {Escape(scenario.Name)}";
        var givenWhenThen = FormatGivenWhenThen(scenario);
        var (resultText, showsEvidence) = DescribeResult(match);
        var evidenceCell = showsEvidence && !string.IsNullOrEmpty(evidenceUrl)
            ? $"[Evidence]({evidenceUrl})"
            : "–"; // en dash: nothing to link to.

        var imageUrl = screenshotUrl is not null && EvidencePageRenderer.ScreenshotFileName(match) is not null
            ? screenshotUrl(match)
            : null;
        if (!string.IsNullOrEmpty(imageUrl))
        {
            var image = $"<a href=\"{imageUrl}\"><img src=\"{imageUrl}\" width=\"320\" alt=\"{Escape(scenario.Id)}\"></a>";
            evidenceCell = evidenceCell == "–" ? image : $"{image}<br>{evidenceCell}";
        }

        return $"| {idAndName} | {givenWhenThen} | {resultText} | {evidenceCell} |";
    }

    private static (string Text, bool ShowsEvidence) DescribeResult(ScenarioMatch match) => match.Kind switch
    {
        ScenarioResultKind.Passed => ("✅ Passed", true),
        ScenarioResultKind.Failed => ("❌ Failed", true),
        ScenarioResultKind.NoTest => ("No test", false),
        ScenarioResultKind.Duplicate => ($"⚠️ Duplicate test ({string.Join(", ", match.MatchedTestNames.Select(Escape))})", false),
        _ => ("?", false),
    };

    private static string FormatGivenWhenThen(Scenario scenario)
    {
        var parts = new List<string>();
        AppendSteps(parts, "Given", scenario.Given);
        AppendSteps(parts, "When", scenario.When);
        AppendSteps(parts, "Then", scenario.Then);
        return string.Join("<br>", parts);
    }

    private static void AppendSteps(List<string> parts, string keyword, IReadOnlyList<string> steps)
    {
        for (var i = 0; i < steps.Count; i++)
        {
            parts.Add($"{(i == 0 ? keyword : "And")} {Escape(steps[i])}");
        }
    }

    private static string Escape(string text) => text.Replace("|", "\\|");
}
