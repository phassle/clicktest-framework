using System.Text.RegularExpressions;
using PrComment;
using PrComment.Core;

namespace PrComment;

/// <summary>
/// The PR comment script's entry point (ticket 47). Wires PrComment.Core's
/// unit-tested logic (GherkinParser, TrxReader, ScenarioMatcher,
/// CommentRenderer) to GitHubClient's `gh`-CLI calls: finds the Spec behind
/// the pull request, parses its Gherkin, matches it against the TRX report,
/// and posts or updates the one PR comment.
///
/// Exit codes (distinct from clicktest run's -- this script reports on a
/// run that already happened, it does not run the Click tests itself):
///   0  Comment posted/updated; no Scenario is bound to more than one test.
///   1  At least one Scenario is bound to more than one Click test
///      (ticket 29: "Two tests for one Scenario fail the check").
///   2  Bad call: missing/malformed arguments.
///   3  Could not find the Spec (no closed/mentioned issue has a parent,
///      and none of them carries its own gherkin block) or the Spec has no
///      fenced gherkin block.
/// </summary>
internal static class Program
{
    private static readonly Regex IssueMention = new(@"#(\d+)", RegexOptions.Compiled);

    private static int Main(string[] args)
    {
        CliOptions options;
        try
        {
            options = CliOptions.Parse(args);
        }
        catch (ArgumentException ex)
        {
            Console.Error.WriteLine(ex.Message);
            Console.Error.WriteLine(CliOptions.Usage);
            return 2;
        }

        var client = new GitHubClient(options.Repo);

        var pullRequest = client.GetPullRequest(options.PullRequestNumber);
        var candidateIssueNumbers = pullRequest.ClosingIssueNumbers
            .Concat(MentionedIssueNumbers(pullRequest.Title))
            .Concat(MentionedIssueNumbers(pullRequest.Body))
            .Distinct()
            .OrderBy(n => n)
            .ToList();

        var spec = FindSpec(client, candidateIssueNumbers);
        if (spec is null)
        {
            Console.Error.WriteLine(
                "Could not find a Spec among the pull request's closed/mentioned issues: " +
                string.Join(", ", candidateIssueNumbers.Select(n => $"#{n}")) +
                ". A Spec is an issue with no parent of its own that holds a fenced ```gherkin block, " +
                "or the parent of one of the issues above.");
            return 3;
        }

        var (specNumber, specBody) = spec.Value;

        if (!GherkinParser.TryExtractGherkinBlock(specBody, out var gherkinText))
        {
            Console.Error.WriteLine($"Spec #{specNumber} has no fenced ```gherkin block.");
            return 3;
        }

        var scenarios = GherkinParser.Parse(gherkinText);
        var category = $"Spec-{specNumber}";

        var testResults = options.TrxPath is not null && File.Exists(options.TrxPath)
            ? TrxReader.Read(File.ReadAllText(options.TrxPath))
            : Array.Empty<TrxTestResult>();

        var testCategories = ReadClickTestCategories(options.ClickTestsDir);

        var matches = ScenarioMatcher.Match(scenarios, testResults, testCategories, category);
        var comment = CommentRenderer.Render(specNumber, matches, options.EvidenceUrl);

        client.UpsertPullRequestComment(options.PullRequestNumber, comment, CommentRenderer.MarkerFor(specNumber));

        var duplicateCount = matches.Count(m => m.Kind == ScenarioResultKind.Duplicate);
        if (duplicateCount > 0)
        {
            Console.Error.WriteLine($"{duplicateCount} Scenario(s) are bound to more than one Click test. See the posted comment.");
            return 1;
        }

        Console.WriteLine($"Posted the Scenario-results comment on #{options.PullRequestNumber} for Spec #{specNumber}.");
        return 0;
    }

    /// <summary>
    /// Finds the Spec behind the given issue numbers (ticket 47: "A script
    /// reads the issues the pull request closes or mentions, their parent
    /// Spec"). Tries each candidate's parent first (the normal case: the PR
    /// closes a ticket, which is a sub-issue of the Spec); falls back to
    /// treating the candidate itself as the Spec when it carries its own
    /// gherkin block (the PR mentions/closes the Spec issue directly).
    /// </summary>
    private static (int Number, string Body)? FindSpec(GitHubClient client, IReadOnlyList<int> candidateIssueNumbers)
    {
        foreach (var issueNumber in candidateIssueNumbers)
        {
            (int Number, string Body)? parent;
            try
            {
                parent = client.TryGetParentIssue(issueNumber);
            }
            catch (InvalidOperationException)
            {
                continue; // e.g. the issue number does not exist in this repo; try the next candidate.
            }

            if (parent is not null)
            {
                return parent;
            }

            try
            {
                var body = client.GetIssueBody(issueNumber);
                if (GherkinParser.TryExtractGherkinBlock(body, out _))
                {
                    return (issueNumber, body);
                }
            }
            catch (InvalidOperationException)
            {
                continue;
            }
        }

        return null;
    }

    /// <summary>
    /// Scans every <c>.cs</c> file under <paramref name="clickTestsDir"/>
    /// for the <c>[Category(...)]</c>/<c>[Test]</c> binding (ticket 47: a
    /// real TRX carries no category information, so this reads it from the
    /// source instead -- see <see cref="ClickTestCategoryReader"/>). A file
    /// that fails to read (permissions, odd encoding) is skipped rather
    /// than failing the whole run; its tests then simply match no category
    /// and show as "no test", the same safe fallback an unmatched method
    /// name already produces.
    /// </summary>
    private static IReadOnlyDictionary<string, IReadOnlyList<string>> ReadClickTestCategories(string clickTestsDir)
    {
        var merged = new Dictionary<string, IReadOnlyList<string>>();
        if (!Directory.Exists(clickTestsDir))
        {
            return merged;
        }

        foreach (var path in Directory.EnumerateFiles(clickTestsDir, "*.cs", SearchOption.AllDirectories))
        {
            string text;
            try
            {
                text = File.ReadAllText(path);
            }
            catch (IOException)
            {
                continue;
            }

            foreach (var (methodName, categories) in ClickTestCategoryReader.Read(text))
            {
                merged[methodName] = categories;
            }
        }

        return merged;
    }

    private static IEnumerable<int> MentionedIssueNumbers(string text) =>
        IssueMention.Matches(text ?? string.Empty)
            .Select(m => int.TryParse(m.Groups[1].Value, out var n) ? n : (int?)null)
            .Where(n => n is not null)
            .Select(n => n!.Value);
}
