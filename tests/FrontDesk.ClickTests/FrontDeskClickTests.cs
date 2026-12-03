using NUnit.Framework;
using FrontDesk.ClickTests.Shared;

namespace FrontDesk.ClickTests;

/// <summary>
/// Ticket 46: the four Scenarios on its Covers: line (AS-1, AS-4, AS-5,
/// AS-6), all under AC1, "Search for a member" (Spec 40). One ordinary
/// NUnit test per Scenario (ticket 29): the category is Spec-40 and each
/// method name starts with the Scenario id, so CI can match a test to its
/// Scenario on name alone.
/// </summary>
[TestFixture]
[Category("Spec-40")]
public class FrontDeskClickTests : ClickTestBase
{
    [Test]
    [CancelAfter(120_000)] // One Click test, start to finish: 2 minutes (ticket 30).
    public void AS_1_Search_for_a_member()
    {
        // Given the front desk app is open on 2026-01-15 (ClickTestBase.StartApp, FixtureToday)

        // When
        MainWindow.SearchFor("lind");

        // Then
        MainWindow.WaitForResult("Anna Lindqvist", "Active");
    }

    // DEMO (throwaway, do not merge): a second test claiming AS-1, for
    // ticket 47's live Duplicate demonstration. Two tests for one Scenario
    // must fail the check (ticket 29).
    [Test]
    [CancelAfter(120_000)]
    public void AS_1_Search_for_a_member_again()
    {
        MainWindow.SearchFor("lind");
        MainWindow.WaitForResult("Anna Lindqvist", "Active");
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_4_An_empty_search_asks_for_a_name()
    {
        // Given the front desk app is open on 2026-01-15

        // When
        MainWindow.SearchFor(string.Empty);

        // Then
        MainWindow.WaitForStatusText("Enter a name to search");
        MainWindow.WaitForNoResults();
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_5_A_search_with_no_matches_says_so()
    {
        // Given the front desk app is open on 2026-01-15

        // When
        MainWindow.SearchFor("zzzz");

        // Then
        MainWindow.WaitForStatusText("No members found");
        MainWindow.WaitForNoResults();
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_6_A_blocked_member_appears_in_the_search()
    {
        // Given the front desk app is open on 2026-01-15

        // When
        MainWindow.SearchFor("Maria Ek");

        // Then
        MainWindow.WaitForResult("Maria Ek", "Blocked");
    }
}
