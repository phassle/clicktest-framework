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
///      Also when no Spec is linked to the pull request (none of its
///      closed/mentioned issues is a Spec or the child of one, or it
///      mentions none): a PR that touches no Spec is normal, and failing
///      Click tests already fail the job through `clicktest run` itself.
///      Then the comment says so instead of listing Scenarios, and
///      --page-only writes no page.
///   1  At least one Scenario is bound to more than one Click test
///      (ticket 29: "Two tests for one Scenario fail the check").
///   2  Bad call: missing/malformed arguments.
///   3  The Spec (named by --spec, or found from the pull request) has no
///      fenced gherkin block.
///   4  A GitHub call failed: the pull request or the --spec issue does not
///      exist, or a call failed outright (bad credentials, a rate limit, a
///      network error, no gh). One line on stderr says which. A linked issue
///      that does not exist is not a failure: the Spec search skips it.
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

        try
        {
            return Run(options);
        }
        catch (GitHubNotFoundException ex)
        {
            Console.Error.WriteLine(ex.Message);
            return 4;
        }
        catch (GitHubApiFailureException ex)
        {
            Console.Error.WriteLine($"A GitHub API call failed: {ex.Message}");
            return 4;
        }
    }

    /// <summary>
    /// Everything after parsing the command line. Every GitHub call happens
    /// in here, so a GitHub failure anywhere reaches <see cref="Main"/>'s
    /// one mapping to exit 4.
    /// </summary>
    private static int Run(CliOptions options)
    {
        var client = new GitHubClient(options.Repo);

        var candidateIssueNumbers = new List<int>();
        if (options.SpecNumber is { } givenSpec)
        {
            candidateIssueNumbers.Add(givenSpec);
        }
        else
        {
            var pullRequest = client.GetPullRequest(options.PullRequestNumber!.Value);
            candidateIssueNumbers = pullRequest.ClosingIssueNumbers
                .Concat(MentionedIssueNumbers(pullRequest.Title))
                .Concat(MentionedIssueNumbers(pullRequest.Body))
                .Distinct()
                .OrderBy(n => n)
                .ToList();
        }

        // --spec names the Spec itself: read it directly, not through
        // FindSpec, which tries a candidate's parent first.
        (int Number, string Body)? spec = options.SpecNumber is { } named
            ? (named, client.GetIssueBody(named))
            : FindSpec(client, candidateIssueNumbers);

        if (spec is null)
        {
            return ReportNoSpec(client, options, candidateIssueNumbers);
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

        if (options.EvidenceDir is not null)
        {
            var pagePath = WriteEvidencePage(options, specNumber, matches);
            Console.WriteLine($"Wrote the evidence page: {pagePath}");
        }

        if (options.PageOnly)
        {
            return matches.Any(m => m.Kind == ScenarioResultKind.Duplicate) ? 1 : 0;
        }

        Func<ScenarioMatch, string?>? screenshotUrl = null;
        if (!string.IsNullOrEmpty(options.ScreenshotBaseUrl))
        {
            var baseUrl = options.ScreenshotBaseUrl.TrimEnd('/');
            screenshotUrl = m => EvidencePageRenderer.ScreenshotFileName(m) is { } file
                ? $"{baseUrl}/{Uri.EscapeDataString(file)}?raw=true"
                : null;
        }

        var comment = CommentRenderer.Render(specNumber, matches, options.EvidenceUrl, screenshotUrl);

        client.UpsertPullRequestComment(options.PullRequestNumber!.Value, comment, CommentRenderer.MarkerPrefix);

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
    /// No Spec is linked to the pull request. Not a failure: says so, writes
    /// no evidence page (there are no Scenarios to show), and outside
    /// --page-only replaces the PR's report comment with a short one.
    /// </summary>
    private static int ReportNoSpec(GitHubClient client, CliOptions options, IReadOnlyList<int> candidateIssueNumbers)
    {
        var checkedIssues = candidateIssueNumbers.Count > 0
            ? " Issues checked: " + string.Join(", ", candidateIssueNumbers.Select(n => $"#{n}")) + "."
            : " The pull request mentions no issues.";
        Console.WriteLine(CommentRenderer.NoSpecMessage + checkedIssues);

        if (options.PageOnly)
        {
            return 0;
        }

        var comment = CommentRenderer.RenderNoSpec(TryReadTestResults(options.TrxPath), options.EvidenceUrl);
        client.UpsertPullRequestComment(options.PullRequestNumber!.Value, comment, CommentRenderer.MarkerPrefix);
        Console.WriteLine($"Posted the no-Spec comment on #{options.PullRequestNumber}.");
        return 0;
    }

    /// <summary>The TRX's results, or null when there is none or it cannot be read.</summary>
    private static IReadOnlyList<TrxTestResult>? TryReadTestResults(string? trxPath)
    {
        if (string.IsNullOrEmpty(trxPath) || !File.Exists(trxPath))
        {
            return null;
        }

        try
        {
            return TrxReader.Read(File.ReadAllText(trxPath));
        }
        catch (Exception ex) when (ex is System.Xml.XmlException or IOException)
        {
            return null;
        }
    }

    /// <summary>
    /// Writes <c>evidence.html</c> into the run's Evidence folder (issue #69),
    /// with every screenshot the folder holds embedded as a data URI, so the
    /// page is one file that opens anywhere: inside the downloaded artifact,
    /// or in the caller's own checkout after an Inner loop run.
    /// </summary>
    private static string WriteEvidencePage(CliOptions options, int specNumber, IReadOnlyList<ScenarioMatch> matches)
    {
        var dir = options.EvidenceDir!;
        var label = options.RunLabel ?? $"Evidence folder {Path.GetFileName(Path.GetFullPath(dir).TrimEnd(Path.DirectorySeparatorChar))}";
        var files = Directory.EnumerateFiles(dir, "*.png", SearchOption.AllDirectories).ToList();
        var page = EvidencePageRenderer.Render(new EvidencePageInfo(specNumber, label), matches, methodName =>
        {
            var path = EvidenceFiles.FindScreenshot(files, methodName);
            return path is null ? null : "data:image/png;base64," + Convert.ToBase64String(File.ReadAllBytes(path));
        });

        var pagePath = Path.Combine(dir, "evidence.html");
        File.WriteAllText(pagePath, page);
        return pagePath;
    }

    /// <summary>
    /// Finds the Spec behind the given issue numbers (ticket 47: "A script
    /// reads the issues the pull request closes or mentions, their parent
    /// Spec"). Tries each candidate's parent first (the normal case: the PR
    /// closes a ticket, which is a sub-issue of the Spec); falls back to
    /// treating the candidate itself as the Spec when it carries its own
    /// gherkin block (the PR mentions/closes the Spec issue directly).
    ///
    /// A candidate whose parent has no gherkin block is not a resolution --
    /// it keeps trying the remaining candidates instead of stopping on the
    /// first parent found (fixes #63, found live on PR #59: a PR body that
    /// mentions an unrelated issue earlier in sort order than the real
    /// ticket resolved to that issue's non-Spec parent and failed, before
    /// ever trying the candidate whose parent was the real Spec).
    ///
    /// <see cref="GitHubApiFailureException"/> is deliberately not caught
    /// here: that is a real failure (auth, rate limit, network), not "this
    /// candidate doesn't resolve", so it propagates to the caller.
    /// </summary>
    private static (int Number, string Body)? FindSpec(GitHubClient client, IReadOnlyList<int> candidateIssueNumbers)
    {
        foreach (var issueNumber in candidateIssueNumbers)
        {
            // An issue number that does not exist answers 404 here, which is
            // "no parent"; GetIssueBody below then reports it as not found.
            var parent = client.TryGetParentIssue(issueNumber);

            if (parent is not null)
            {
                if (GherkinParser.TryExtractGherkinBlock(parent.Value.Body, out _))
                {
                    return parent;
                }

                continue; // This candidate's parent is not itself a Spec; try the next candidate.
            }

            try
            {
                var body = client.GetIssueBody(issueNumber);
                if (GherkinParser.TryExtractGherkinBlock(body, out _))
                {
                    return (issueNumber, body);
                }
            }
            catch (GitHubNotFoundException)
            {
                continue; // The mentioned number is not an issue in this repo; try the next candidate.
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
