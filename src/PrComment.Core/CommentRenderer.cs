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
    public static string MarkerFor(int specNumber) => $"<!-- clicktest-scenario-report: spec-{specNumber} -->";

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
