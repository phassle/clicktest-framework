using System.Text.RegularExpressions;

namespace PrComment.Core;

/// <summary>
/// Reads the Spec's own Gherkin, per ticket 29 ("The Gherkin lives in the
/// Spec, a GitHub issue, in one fenced <c>gherkin</c> block, with AS-n
/// ids"). This parser never executes Gherkin (Reqnroll is not used, per the
/// same ticket) -- it only turns the text into <see cref="Scenario"/>
/// records for <see cref="ScenarioMatcher"/> and <see cref="CommentRenderer"/>.
/// </summary>
public static class GherkinParser
{
    private static readonly Regex GherkinFence = new(
        @"```gherkin\r?\n(?<body>.*?)```",
        RegexOptions.Singleline | RegexOptions.Compiled);

    private static readonly Regex ScenarioLine = new(
        @"^Scenario:\s*(?<id>\S+)\s+(?<name>.+)$",
        RegexOptions.Compiled);

    private static readonly Regex StepLine = new(
        @"^(?<keyword>Given|When|Then|And|But)\b\s*(?<text>.*)$",
        RegexOptions.Compiled);

    /// <summary>
    /// Finds the first fenced ```gherkin block in an issue body (the Spec's
    /// own "## Scenarios" section). False when the issue has none -- the
    /// caller then knows this issue is not itself the Spec.
    /// </summary>
    public static bool TryExtractGherkinBlock(string issueBody, out string gherkinText)
    {
        var match = GherkinFence.Match(issueBody ?? string.Empty);
        if (!match.Success)
        {
            gherkinText = string.Empty;
            return false;
        }

        gherkinText = match.Groups["body"].Value;
        return true;
    }

    /// <summary>
    /// Parses the body of a ```gherkin fence (everything between the fence
    /// markers, as <see cref="TryExtractGherkinBlock"/> returns it) into one
    /// <see cref="Scenario"/> per <c>Scenario:</c> line, in the order they
    /// appear. A line's Gherkin keyword decides which step list it joins: a
    /// Given/When/Then line starts (or continues) its own section; an
    /// And/But line joins whichever section came before it. Comment lines
    /// (<c>#</c>), tag lines (<c>@</c>) and the Feature line are ignored.
    /// </summary>
    public static IReadOnlyList<Scenario> Parse(string gherkinText)
    {
        var scenarios = new List<Scenario>();

        string? currentId = null;
        string? currentName = null;
        var given = new List<string>();
        var when = new List<string>();
        var then = new List<string>();
        string? lastKeyword = null;

        void FlushCurrentScenario()
        {
            if (currentId is not null)
            {
                scenarios.Add(new Scenario(currentId, currentName ?? string.Empty, given, when, then));
            }

            given = new List<string>();
            when = new List<string>();
            then = new List<string>();
        }

        foreach (var rawLine in (gherkinText ?? string.Empty).Replace("\r\n", "\n").Split('\n'))
        {
            var line = rawLine.Trim();
            if (line.Length == 0 || line.StartsWith('#') || line.StartsWith('@') || line.StartsWith("Feature:"))
            {
                continue;
            }

            var scenarioMatch = ScenarioLine.Match(line);
            if (scenarioMatch.Success)
            {
                FlushCurrentScenario();
                currentId = scenarioMatch.Groups["id"].Value;
                currentName = scenarioMatch.Groups["name"].Value;
                lastKeyword = null;
                continue;
            }

            if (currentId is null)
            {
                continue; // Nothing before the first "Scenario:" line matters here.
            }

            var stepMatch = StepLine.Match(line);
            if (!stepMatch.Success)
            {
                continue;
            }

            var keyword = stepMatch.Groups["keyword"].Value;
            var text = stepMatch.Groups["text"].Value.Trim();
            var effectiveKeyword = keyword is "And" or "But" ? lastKeyword ?? "Given" : keyword;

            var target = effectiveKeyword switch
            {
                "Given" => given,
                "When" => when,
                "Then" => then,
                _ => given,
            };
            target.Add(text);
            lastKeyword = effectiveKeyword;
        }

        FlushCurrentScenario();
        return scenarios;
    }
}
