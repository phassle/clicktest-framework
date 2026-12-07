using System.Text.Json;

namespace PrComment.Core;

/// <summary>
/// Picks the report comment out of a pull request's comments, as
/// <c>gh api --paginate --slurp repos/{owner}/{repo}/issues/{n}/comments</c>
/// prints them: one outer array holding one array of comments per page.
/// </summary>
public static class PullRequestComments
{
    /// <summary>
    /// The id of the first comment, oldest first across all pages, whose
    /// body contains <paramref name="marker"/>; null when none does.
    /// </summary>
    public static long? FindIdContaining(string slurpedPagesJson, string marker)
    {
        using var document = JsonDocument.Parse(slurpedPagesJson);
        foreach (var page in document.RootElement.EnumerateArray())
        {
            foreach (var comment in page.EnumerateArray())
            {
                var body = comment.TryGetProperty("body", out var bodyElement) && bodyElement.ValueKind == JsonValueKind.String
                    ? bodyElement.GetString()!
                    : string.Empty;
                if (body.Contains(marker, StringComparison.Ordinal))
                {
                    // A comment id can exceed Int32.MaxValue.
                    return comment.GetProperty("id").GetInt64();
                }
            }
        }

        return null;
    }
}
