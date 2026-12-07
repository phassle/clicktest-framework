using System.Text.Json;

namespace PrComment.Core;

/// <summary>
/// Decides whether a failed <c>gh api</c> call means "the resource was not
/// found" -- an expected condition, such as an issue with no parent -- or
/// some other failure (bad credentials, rate limit, a network error) that
/// must not be silently treated the same way. Pure, so it is unit-tested
/// here even though the code that calls <c>gh</c> itself is not (see
/// <c>GitHubClient</c>'s own doc comment).
///
/// Found in review of ticket 47's <c>GitHubClient.TryGetParentIssue</c>,
/// which previously treated any non-zero exit from that call as "no
/// parent", turning a transient failure into a misleading "Could not find
/// a Spec" error.
/// </summary>
public static class GitHubApiFailure
{
    /// <summary>
    /// True only when the failed call's own response is GitHub's "404 Not
    /// Found" error: its JSON error body's <c>"status"</c> field is the
    /// string <c>"404"</c> (verified live against this repo: <c>gh api
    /// .../issues/{n}/parent</c> for an issue with no parent), or, when
    /// that body cannot be read, <c>gh</c>'s own stderr names <c>(HTTP
    /// 404)</c> or GraphQL's <c>Could not resolve to a ...</c> (a pull
    /// request or issue number that does not exist). Any other shape -- a different status (401 bad
    /// credentials, 403 rate limit, 5xx), or no status at all, which is
    /// what a network error's plain-text message gives -- is NOT "not
    /// found": it is a real failure the caller must surface, not swallow.
    /// </summary>
    public static bool IsNotFound(string? stdout, string? stderr)
    {
        if (TryGetStatus(stdout, out var status))
        {
            return status == "404";
        }

        var error = stderr ?? string.Empty;
        return error.Contains("(HTTP 404)", StringComparison.Ordinal)
            // gh pr view / gh issue view go through GraphQL, which answers a
            // missing number with this text instead of an HTTP 404.
            || error.Contains("GraphQL: Could not resolve to a", StringComparison.Ordinal);
    }

    /// <summary>
    /// A failed call's message on one line, for stderr: gh's own stderr, or
    /// its stdout when stderr is empty, with line breaks turned into spaces.
    /// </summary>
    public static string OneLine(string? stdout, string? stderr)
    {
        var text = string.IsNullOrWhiteSpace(stderr) ? stdout ?? string.Empty : stderr;
        return string.Join(' ', text.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));
    }

    private static bool TryGetStatus(string? json, out string status)
    {
        status = string.Empty;
        if (string.IsNullOrWhiteSpace(json))
        {
            return false;
        }

        try
        {
            using var document = JsonDocument.Parse(json);
            if (document.RootElement.ValueKind == JsonValueKind.Object &&
                document.RootElement.TryGetProperty("status", out var statusElement) &&
                statusElement.ValueKind == JsonValueKind.String)
            {
                status = statusElement.GetString() ?? string.Empty;
                return true;
            }
        }
        catch (JsonException)
        {
            // Not JSON at all -- e.g. "error connecting to api.github.com"
            // from a network failure, which carries no status either way.
        }

        return false;
    }
}
