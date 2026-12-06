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
}
