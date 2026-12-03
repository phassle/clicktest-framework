namespace FrontDesk.Core;

/// <summary>Which of AC1's three shapes a search result took.</summary>
public enum SearchResultKind
{
    /// <summary>"An empty search does not search."</summary>
    EmptyQuery,

    /// <summary>"A search with no matches says so."</summary>
    NoMatches,

    /// <summary>At least one member matched.</summary>
    Matches,
}

/// <summary>
/// The outcome of one search: which of AC1's three shapes it took, and the
/// matches (empty for <see cref="SearchResultKind.EmptyQuery"/> and
/// <see cref="SearchResultKind.NoMatches"/>).
/// </summary>
public sealed record SearchResult(SearchResultKind Kind, IReadOnlyList<Member> Members)
{
    public static readonly SearchResult Empty = new(SearchResultKind.EmptyQuery, Array.Empty<Member>());
    public static readonly SearchResult NotFound = new(SearchResultKind.NoMatches, Array.Empty<Member>());
}

/// <summary>
/// AC1 (Spec 40, "Search for a member"): a member's logic behind the form,
/// built with TDD as a unit test that needs no Desktop session. A pure
/// function over an in-memory list -- <see cref="MemberRepository"/> is the
/// separate seam that loads that list from the fixture database.
/// </summary>
public static class MemberSearch
{
    /// <summary>
    /// Matches any part of a member's name, ignoring case, and returns every
    /// match sorted by name -- whatever the member's member status (AC1: "The
    /// list includes every member, whatever their member status").
    /// </summary>
    public static SearchResult Search(IReadOnlyList<Member> members, string query)
    {
        if (string.IsNullOrWhiteSpace(query))
        {
            return SearchResult.Empty;
        }

        var matches = members
            .Where(member => member.Name.StartsWith(query, StringComparison.OrdinalIgnoreCase)) // DEMO BUG (throwaway, never merge)
            .OrderBy(member => member.Name, StringComparer.Ordinal)
            .ToList();

        return matches.Count == 0 ? SearchResult.NotFound : new SearchResult(SearchResultKind.Matches, matches);
    }
}
