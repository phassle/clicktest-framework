namespace PrComment;

/// <summary>The command line `dotnet run --project src/PrComment -- ...` takes.</summary>
public sealed record CliOptions(
    string Repo,
    int? PullRequestNumber,
    string ClickTestsDir,
    string? TrxPath,
    string? EvidenceUrl,
    int? SpecNumber = null,
    string? EvidenceDir = null,
    string? ScreenshotBaseUrl = null,
    string? RunLabel = null,
    bool PageOnly = false)
{
    public const string Usage =
        "Usage: PrComment --repo <owner/name> (--pr <number> | --spec <number> --page-only) --click-tests-dir <path>\n" +
        "                 [--trx <path>] [--evidence-url <url>] [--evidence-dir <path>] [--run-label <text>]\n" +
        "                 [--screenshot-base-url <url>] [--page-only]\n" +
        "  --evidence-dir   the run's Evidence folder: its screenshots go into evidence.html, written there (issue #69)\n" +
        "  --page-only      write evidence.html and post no comment\n" +
        "  --spec           the Spec's issue number, instead of finding it from the pull request";

    public static CliOptions Parse(string[] args)
    {
        string? repo = null;
        int? pullRequestNumber = null;
        string? clickTestsDir = null;
        string? trxPath = null;
        string? evidenceUrl = null;
        int? specNumber = null;
        string? evidenceDir = null;
        string? screenshotBaseUrl = null;
        string? runLabel = null;
        var pageOnly = false;

        for (var i = 0; i < args.Length; i++)
        {
            switch (args[i])
            {
                case "--repo":
                    repo = RequireValue(args, ref i, "--repo");
                    break;
                case "--pr":
                    var value = RequireValue(args, ref i, "--pr");
                    if (!int.TryParse(value, out var parsed))
                    {
                        throw new ArgumentException($"--pr must be a number, got '{value}'.");
                    }
                    pullRequestNumber = parsed;
                    break;
                case "--click-tests-dir":
                    clickTestsDir = RequireValue(args, ref i, "--click-tests-dir");
                    break;
                case "--trx":
                    trxPath = RequireValue(args, ref i, "--trx");
                    break;
                case "--evidence-url":
                    evidenceUrl = RequireValue(args, ref i, "--evidence-url");
                    break;
                case "--spec":
                    var specValue = RequireValue(args, ref i, "--spec");
                    if (!int.TryParse(specValue, out var specParsed))
                    {
                        throw new ArgumentException($"--spec must be a number, got '{specValue}'.");
                    }
                    specNumber = specParsed;
                    break;
                case "--evidence-dir":
                    evidenceDir = RequireValue(args, ref i, "--evidence-dir");
                    break;
                case "--screenshot-base-url":
                    screenshotBaseUrl = RequireValue(args, ref i, "--screenshot-base-url");
                    break;
                case "--run-label":
                    runLabel = RequireValue(args, ref i, "--run-label");
                    break;
                case "--page-only":
                    pageOnly = true;
                    break;
                default:
                    throw new ArgumentException($"Unknown argument: {args[i]}");
            }
        }

        if (string.IsNullOrEmpty(repo))
        {
            throw new ArgumentException("--repo is required (owner/name).");
        }

        if (pullRequestNumber is null && !(pageOnly && specNumber is not null))
        {
            throw new ArgumentException("--pr is required (the pull request number), unless --spec and --page-only are both given.");
        }

        if (pageOnly && string.IsNullOrEmpty(evidenceDir))
        {
            throw new ArgumentException("--page-only needs --evidence-dir: the folder evidence.html is written to.");
        }

        if (string.IsNullOrEmpty(clickTestsDir))
        {
            throw new ArgumentException(
                "--click-tests-dir is required: the directory of .cs files ClickTestCategoryReader scans for " +
                "[Category(\"Spec-<n>\")]/[Test] bindings, since a real TRX carries no category information.");
        }

        return new CliOptions(repo, pullRequestNumber, clickTestsDir, trxPath, evidenceUrl,
            specNumber, evidenceDir, screenshotBaseUrl, runLabel, pageOnly);
    }

    private static string RequireValue(string[] args, ref int i, string flag)
    {
        if (i + 1 >= args.Length)
        {
            throw new ArgumentException($"{flag} needs a value.");
        }

        i++;
        return args[i];
    }
}
