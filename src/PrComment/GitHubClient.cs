using System.Diagnostics;
using System.Text.Json;
using PrComment.Core;

namespace PrComment;

/// <summary>
/// Everything that talks to GitHub, through the <c>gh</c> CLI. This is the
/// one place in the PR comment script that touches the network -- like
/// lib/clicktest's ssh/scp-touching functions, it is not unit-tested, only
/// exercised live (ticket 47's demonstration; see docs/known-limitations.md
/// for what that live exercise has and has not covered).
/// </summary>
public sealed class GitHubClient(string repo)
{
    /// <summary>
    /// A pull request's body, title and the issues GitHub itself resolved
    /// as "closed by" this PR (from a <c>Closes #n</c>-style line in its
    /// body). Ticket 47: "the issues the pull request closes or mentions."
    /// </summary>
    public PullRequest GetPullRequest(int pullRequestNumber)
    {
        string json;
        try
        {
            json = RunGh("pr", "view", pullRequestNumber.ToString(), "--repo", repo,
                "--json", "body,title,closingIssuesReferences");
        }
        catch (GitHubNotFoundException ex)
        {
            throw new GitHubNotFoundException($"Pull request #{pullRequestNumber} does not exist in {repo}. ({ex.Message})");
        }

        using var document = JsonDocument.Parse(json);
        var root = document.RootElement;

        var closingIssueNumbers = root.GetProperty("closingIssuesReferences")
            .EnumerateArray()
            .Select(e => e.GetProperty("number").GetInt32())
            .ToList();

        return new PullRequest(
            root.GetProperty("body").GetString() ?? string.Empty,
            root.GetProperty("title").GetString() ?? string.Empty,
            closingIssueNumbers);
    }

    /// <summary>An issue's own body, by number.</summary>
    public string GetIssueBody(int issueNumber)
    {
        string json;
        try
        {
            json = RunGh("issue", "view", issueNumber.ToString(), "--repo", repo, "--json", "body");
        }
        catch (GitHubNotFoundException ex)
        {
            throw new GitHubNotFoundException($"Issue #{issueNumber} does not exist in {repo}. ({ex.Message})");
        }

        using var document = JsonDocument.Parse(json);
        return document.RootElement.GetProperty("body").GetString() ?? string.Empty;
    }

    /// <summary>
    /// The parent issue's number and body, through the sub-issues REST
    /// endpoint (<c>GET /repos/{owner}/{repo}/issues/{n}/parent</c>, verified
    /// against this repo while building ticket 47). Null when the issue has
    /// no parent (the endpoint answers 404), which is not an error here: it
    /// just means this issue is not a sub-issue of a Spec.
    ///
    /// Any other failure (bad credentials, rate limit, a network error) is
    /// NOT "no parent": found in review, this used to treat every non-zero
    /// exit the same way, so a transient failure silently turned into
    /// "Could not find a Spec" several frames up. Those now throw
    /// <see cref="GitHubApiFailureException"/> instead, so the caller can
    /// surface them instead of swallowing them. See
    /// <see cref="GitHubApiFailure.IsNotFound"/> for the decision.
    /// </summary>
    public (int Number, string Body)? TryGetParentIssue(int issueNumber)
    {
        var (stdout, stderr, exitCode) = RunProcess("gh", ["api", $"repos/{repo}/issues/{issueNumber}/parent"]);
        if (exitCode != 0)
        {
            if (GitHubApiFailure.IsNotFound(stdout, stderr))
            {
                return null;
            }

            throw new GitHubApiFailureException(
                $"gh api repos/{repo}/issues/{issueNumber}/parent failed (exit {exitCode}): " +
                GitHubApiFailure.OneLine(stdout, stderr));
        }

        using var document = JsonDocument.Parse(stdout);
        var root = document.RootElement;
        return (root.GetProperty("number").GetInt32(), root.GetProperty("body").GetString() ?? string.Empty);
    }

    /// <summary>
    /// Posts <paramref name="commentBody"/> as the pull request's one
    /// Scenario-results comment: updates the earlier comment carrying
    /// <paramref name="marker"/> if one is found, else posts a new one
    /// (ticket 47: "One comment per PR, found again and updated on each
    /// push (use a hidden marker)").
    /// </summary>
    public void UpsertPullRequestComment(int pullRequestNumber, string commentBody, string marker)
    {
        var existingCommentId = FindCommentIdContaining(pullRequestNumber, marker);

        var tempFile = Path.GetTempFileName();
        try
        {
            File.WriteAllText(tempFile, commentBody);
            if (existingCommentId is long id)
            {
                RunGh("api", "--method", "PATCH", $"repos/{repo}/issues/comments/{id}", "-F", $"body=@{tempFile}");
            }
            else
            {
                RunGh("api", "--method", "POST", $"repos/{repo}/issues/{pullRequestNumber}/comments", "-F", $"body=@{tempFile}");
            }
        }
        finally
        {
            File.Delete(tempFile);
        }
    }

    private long? FindCommentIdContaining(int pullRequestNumber, string marker)
    {
        // --paginate follows every page. --slurp (gh 2.48 and later) wraps
        // the pages in one outer array, so the output is always one JSON
        // document whatever gh does with arrays across pages by default.
        var json = RunGh("api", "--paginate", "--slurp", $"repos/{repo}/issues/{pullRequestNumber}/comments?per_page=100");
        return PullRequestComments.FindIdContaining(json, marker);
    }

    /// <summary>
    /// Runs gh and returns its stdout. A failure throws
    /// <see cref="GitHubNotFoundException"/> when GitHub says the thing does
    /// not exist, else <see cref="GitHubApiFailureException"/>.
    /// </summary>
    private static string RunGh(params string[] arguments)
    {
        var (stdout, stderr, exitCode) = RunProcess("gh", arguments);
        if (exitCode != 0)
        {
            var message = $"gh {string.Join(' ', arguments)} failed (exit {exitCode}): {GitHubApiFailure.OneLine(stdout, stderr)}";
            throw GitHubApiFailure.IsNotFound(stdout, stderr)
                ? new GitHubNotFoundException(message)
                : new GitHubApiFailureException(message);
        }

        return stdout;
    }

    private static (string Stdout, string Stderr, int ExitCode) RunProcess(string fileName, string[] arguments)
    {
        var startInfo = new ProcessStartInfo(fileName)
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
        };
        foreach (var argument in arguments)
        {
            startInfo.ArgumentList.Add(argument);
        }

        Process? started;
        try
        {
            started = Process.Start(startInfo);
        }
        catch (System.ComponentModel.Win32Exception ex)
        {
            throw new GitHubApiFailureException($"Could not run '{fileName}': {ex.Message}");
        }

        using var process = started
            ?? throw new GitHubApiFailureException($"Could not start '{fileName}'.");
        var stdout = process.StandardOutput.ReadToEnd();
        var stderr = process.StandardError.ReadToEnd();
        process.WaitForExit();
        return (stdout, stderr, process.ExitCode);
    }
}

/// <summary>A pull request's body, title, and the issue numbers GitHub resolved as closed by it.</summary>
public sealed record PullRequest(string Body, string Title, IReadOnlyList<int> ClosingIssueNumbers);

/// <summary>
/// An unexpected failure from a <c>gh api</c> call that is not a plain
/// "not found" -- bad credentials, a rate limit, a network error. The
/// caller must surface this, never treat it as "the resource doesn't
/// exist".
/// </summary>
public sealed class GitHubApiFailureException(string message) : Exception(message);

/// <summary>GitHub answered that the pull request, issue or comment asked for does not exist.</summary>
public sealed class GitHubNotFoundException(string message) : Exception(message);
