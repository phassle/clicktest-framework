using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="GitHubApiFailure.IsNotFound"/> alone -- the decision
/// found missing in review of <c>GitHubClient.TryGetParentIssue</c>, which
/// used to treat any non-zero <c>gh api</c> exit (auth, rate limit,
/// network) as "parent not found". Only GitHub's own 404 means that;
/// everything else must be surfaced as a real failure, not swallowed.
/// </summary>
[TestFixture]
public class GitHubApiFailureTests
{
    [Test]
    public void A_404_JSON_error_body_is_not_found()
    {
        // Captured live: `gh api repos/{owner}/{repo}/issues/{n}/parent`
        // for an issue with no parent.
        const string stdout = """{"message":"Not Found","documentation_url":"https://docs.github.com/rest/issues/sub-issues#get-parent-issue","status":"404"}""";
        const string stderr = "gh: Not Found (HTTP 404)\n";

        Assert.That(GitHubApiFailure.IsNotFound(stdout, stderr), Is.True);
    }

    [Test]
    public void A_401_bad_credentials_body_is_not_a_not_found()
    {
        // Captured live: `gh api` with a bad token.
        const string stdout = """{"message":"Bad credentials","documentation_url":"https://docs.github.com/rest","status":"401"}""";
        const string stderr = "gh: Bad credentials (HTTP 401)\n";

        Assert.That(GitHubApiFailure.IsNotFound(stdout, stderr), Is.False);
    }

    [Test]
    public void A_403_rate_limit_body_is_not_a_not_found()
    {
        const string stdout = """{"message":"API rate limit exceeded","documentation_url":"https://docs.github.com/rest","status":"403"}""";
        const string stderr = "gh: API rate limit exceeded (HTTP 403)\n";

        Assert.That(GitHubApiFailure.IsNotFound(stdout, stderr), Is.False);
    }

    [Test]
    public void A_network_error_with_no_JSON_body_is_not_a_not_found()
    {
        // Captured live: `gh api` against an unreachable host. No HTTP
        // response at all, so stdout is empty and stderr is plain text,
        // not the "gh: ... (HTTP nnn)" shape.
        Assert.That(GitHubApiFailure.IsNotFound(string.Empty, "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n"), Is.False);
    }

    [Test]
    public void Falls_back_to_stderrs_HTTP_404_text_when_stdout_is_not_JSON()
    {
        Assert.That(GitHubApiFailure.IsNotFound("not json at all", "gh: Not Found (HTTP 404)\n"), Is.True);
    }

    [Test]
    public void A_missing_pull_request_from_gh_pr_view_is_not_found()
    {
        // Captured live: `gh pr view 99999 --json ...` (exit 1, empty stdout).
        Assert.That(GitHubApiFailure.IsNotFound(string.Empty, "GraphQL: Could not resolve to a PullRequest with the number of 99999. (repository.pullRequest)\n"), Is.True);
    }

    [Test]
    public void A_missing_issue_from_gh_issue_view_is_not_found()
    {
        // Captured live: `gh issue view 99999 --json body` (exit 1, empty stdout).
        Assert.That(GitHubApiFailure.IsNotFound(string.Empty, "GraphQL: Could not resolve to an issue or pull request with the number of 99999. (repository.issue)\n"), Is.True);
    }

    [Test]
    public void A_graphql_error_that_is_not_a_missing_object_is_not_a_not_found()
    {
        Assert.That(GitHubApiFailure.IsNotFound(string.Empty, "GraphQL: API rate limit exceeded for user ID 1.\n"), Is.False);
    }

    [Test]
    public void The_message_is_stderr_on_one_line()
    {
        Assert.That(GitHubApiFailure.OneLine("{\"status\":\"401\"}", "error connecting to api.github.com\ncheck your internet connection\n"),
            Is.EqualTo("error connecting to api.github.com check your internet connection"));
    }

    [Test]
    public void The_message_falls_back_to_stdout_when_stderr_is_empty()
    {
        Assert.That(GitHubApiFailure.OneLine("{\"message\":\"Bad credentials\"}\n", "  "),
            Is.EqualTo("{\"message\":\"Bad credentials\"}"));
    }
}
