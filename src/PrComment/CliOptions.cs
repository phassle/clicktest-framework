namespace PrComment;

/// <summary>The command line `dotnet run --project src/PrComment -- ...` takes.</summary>
public sealed record CliOptions(string Repo, int PullRequestNumber, string ClickTestsDir, string? TrxPath, string? EvidenceUrl)
{
    public const string Usage =
        "Usage: PrComment --repo <owner/name> --pr <number> --click-tests-dir <path> [--trx <path>] [--evidence-url <url>]";

    public static CliOptions Parse(string[] args)
    {
        string? repo = null;
        int? pullRequestNumber = null;
        string? clickTestsDir = null;
        string? trxPath = null;
        string? evidenceUrl = null;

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
                default:
                    throw new ArgumentException($"Unknown argument: {args[i]}");
            }
        }

        if (string.IsNullOrEmpty(repo))
        {
            throw new ArgumentException("--repo is required (owner/name).");
        }

        if (pullRequestNumber is null)
        {
            throw new ArgumentException("--pr is required (the pull request number).");
        }

        if (string.IsNullOrEmpty(clickTestsDir))
        {
            throw new ArgumentException(
                "--click-tests-dir is required: the directory of .cs files ClickTestCategoryReader scans for " +
                "[Category(\"Spec-<n>\")]/[Test] bindings, since a real TRX carries no category information.");
        }

        return new CliOptions(repo, pullRequestNumber.Value, clickTestsDir, trxPath, evidenceUrl);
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
