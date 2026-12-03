using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// AC1 (Spec 40): "Search matches any part of the member's name and ignores
/// case." The seam under test is <see cref="MemberSearch.Search"/> alone, a
/// pure function over an in-memory member list -- it needs no Desktop
/// session and no SQLite file, so the data-access seam (<see cref="MemberRepository"/>)
/// is tested separately.
/// </summary>
[TestFixture]
public class MemberSearchTests
{
    [Test]
    public void An_empty_query_does_not_search()
    {
        var members = new[] { new Member(1, "Anna Lindqvist", MemberStatus.Active) };

        var result = MemberSearch.Search(members, "");

        Assert.That(result.Kind, Is.EqualTo(SearchResultKind.EmptyQuery));
        Assert.That(result.Members, Is.Empty);
    }

    [Test]
    public void A_whitespace_only_query_does_not_search()
    {
        var members = new[] { new Member(1, "Anna Lindqvist", MemberStatus.Active) };

        var result = MemberSearch.Search(members, "   ");

        Assert.That(result.Kind, Is.EqualTo(SearchResultKind.EmptyQuery));
    }

    [Test]
    public void A_query_matching_nobody_says_no_members_found()
    {
        var members = new[] { new Member(1, "Anna Lindqvist", MemberStatus.Active) };

        var result = MemberSearch.Search(members, "zzzz");

        Assert.That(result.Kind, Is.EqualTo(SearchResultKind.NoMatches));
        Assert.That(result.Members, Is.Empty);
    }

    [Test]
    public void A_query_matches_any_part_of_the_name_and_ignores_case()
    {
        var anna = new Member(1, "Anna Lindqvist", MemberStatus.Active);
        var members = new[] { anna, new Member(2, "Erik Holm", MemberStatus.Active) };

        var result = MemberSearch.Search(members, "LIND");

        Assert.That(result.Kind, Is.EqualTo(SearchResultKind.Matches));
        Assert.That(result.Members, Is.EqualTo(new[] { anna }));
    }

    [Test]
    public void A_blocked_member_is_still_included_in_the_results()
    {
        var maria = new Member(5, "Maria Ek", MemberStatus.Blocked);
        var members = new[] { maria };

        var result = MemberSearch.Search(members, "Maria Ek");

        Assert.That(result.Kind, Is.EqualTo(SearchResultKind.Matches));
        Assert.That(result.Members, Is.EqualTo(new[] { maria }));
    }

    [Test]
    public void Several_matches_are_sorted_by_name()
    {
        var lina = new Member(6, "Lina Lind", MemberStatus.Active);
        var anna = new Member(1, "Anna Lindqvist", MemberStatus.Active);
        var members = new[] { lina, anna };

        var result = MemberSearch.Search(members, "lind");

        Assert.That(result.Members, Is.EqualTo(new[] { anna, lina }));
    }
}
