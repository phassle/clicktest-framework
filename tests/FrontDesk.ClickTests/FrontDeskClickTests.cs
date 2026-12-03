using NUnit.Framework;
using FrontDesk.ClickTests.Shared;

namespace FrontDesk.ClickTests;

/// <summary>
/// Ticket 46's four Scenarios (AS-1, AS-4, AS-5, AS-6, under AC1, "Search
/// for a member") plus ticket 49's four (AS-2, AS-7, AS-8, AS-9, under AC2,
/// "See a member's subscription status") -- Spec 40. One ordinary NUnit
/// test per Scenario (ticket 29): the category is Spec-40 and each method
/// name starts with the Scenario id, so CI can match a test to its Scenario
/// on name alone.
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

    [Test]
    [CancelAfter(120_000)]
    public void AS_2_See_a_members_subscription_status()
    {
        // Given the front desk app is open on 2026-01-15
        // And the staff member has searched for "Anna Lindqvist"
        MainWindow.SearchFor("Anna Lindqvist");
        MainWindow.WaitForResult("Anna Lindqvist", "Active");

        // When
        MainWindow.SelectMember("Anna Lindqvist");

        // Then
        MainWindow.WaitForSubscriptionStatus("Active");
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_7_A_freeze_that_covers_today_shows_as_frozen()
    {
        // Given the front desk app is open on 2026-01-15
        // And the staff member has searched for "Erik Holm"
        MainWindow.SearchFor("Erik Holm");
        MainWindow.WaitForResult("Erik Holm", "Active");

        // When
        MainWindow.SelectMember("Erik Holm");

        // Then
        MainWindow.WaitForSubscriptionStatus("Frozen");
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_8_A_subscription_being_cancelled_shows_its_end_date()
    {
        // Given the front desk app is open on 2026-01-15
        // And the staff member has searched for "Sara Nyberg"
        MainWindow.SearchFor("Sara Nyberg");
        MainWindow.WaitForResult("Sara Nyberg", "Active");

        // When
        MainWindow.SelectMember("Sara Nyberg");

        // Then
        MainWindow.WaitForSubscriptionStatus("Cancelling, ends 2026-01-31");
    }

    [Test]
    [CancelAfter(120_000)]
    public void AS_9_A_member_without_a_subscription_shows_none()
    {
        // Given the front desk app is open on 2026-01-15
        // And the staff member has searched for "Johan Berg"
        MainWindow.SearchFor("Johan Berg");
        MainWindow.WaitForResult("Johan Berg", "Active");

        // When
        MainWindow.SelectMember("Johan Berg");

        // Then
        MainWindow.WaitForSubscriptionStatus("No active subscription");
    }
}
