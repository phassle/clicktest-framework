using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// MemberRepository is the data-access seam: it reads beefcake's SQLite file
/// directly, with plain SQL and no ORM (Spec 40, "The front desk app";
/// ticket 28). These tests run against the real checked-in fixture
/// (fixtures/front-desk/front-desk.db, documented in NOTE.md beside it) --
/// the same file a Click test copies and the app opens -- rather than a
/// database built only for this test, so a change to schema.sql or seed.sql
/// that breaks the mapping shows up here, with no Desktop session needed.
/// </summary>
[TestFixture]
public class MemberRepositoryTests
{
    private static string FixtureDatabasePath()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, "fixtures", "front-desk", "front-desk.db");
            if (File.Exists(candidate))
            {
                return candidate;
            }
            dir = dir.Parent;
        }
        throw new FileNotFoundException("Could not find fixtures/front-desk/front-desk.db by walking up from " + AppContext.BaseDirectory);
    }

    [Test]
    public void GetAllMembers_returns_every_row_in_the_fixture()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var members = repository.GetAllMembers();

        Assert.That(members.Count, Is.EqualTo(9));
    }

    [Test]
    public void GetAllMembers_maps_the_cast_members_name_and_status()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var members = repository.GetAllMembers();

        var anna = members.Single(m => m.Name == "Anna Lindqvist");
        Assert.That(anna.Status, Is.EqualTo(MemberStatus.Active));

        var maria = members.Single(m => m.Name == "Maria Ek");
        Assert.That(maria.Status, Is.EqualTo(MemberStatus.Blocked));

        var zara = members.Single(m => m.Name == "Zara Ziegler");
        Assert.That(zara.Status, Is.EqualTo(MemberStatus.Former));
    }

    // AC2's cast (Spec 40, "The cast"; fixtures/front-desk/seed.sql): Anna
    // (member 1) has one active subscription with no freeze; Erik (member 2)
    // has one active subscription with a freeze covering the fixture date;
    // Sara (member 3) has one cancelling subscription ending after the
    // fixture date; Johan (member 4) has none.

    [Test]
    public void GetSubscriptionsForMember_returns_annas_single_active_subscription()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var subscriptions = repository.GetSubscriptionsForMember(1);

        var subscription = subscriptions.Single();
        Assert.That(subscription.State, Is.EqualTo(SubscriptionState.Active));
        Assert.That(subscription.StartDate, Is.EqualTo(new DateOnly(2025, 1, 1)));
        Assert.That(subscription.EndDate, Is.Null);
    }

    [Test]
    public void GetSubscriptionsForMember_returns_saras_cancelling_subscription_with_its_end_date()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var subscription = repository.GetSubscriptionsForMember(3).Single();

        Assert.That(subscription.State, Is.EqualTo(SubscriptionState.Cancelling));
        Assert.That(subscription.EndDate, Is.EqualTo(new DateOnly(2026, 1, 31)));
    }

    [Test]
    public void GetSubscriptionsForMember_returns_nothing_for_johan_who_has_no_subscription()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var subscriptions = repository.GetSubscriptionsForMember(4);

        Assert.That(subscriptions, Is.Empty);
    }

    [Test]
    public void GetFreezesForSubscriptions_returns_eriks_freeze_covering_the_fixture_date()
    {
        var repository = new MemberRepository(FixtureDatabasePath());
        var eriksSubscription = repository.GetSubscriptionsForMember(2).Single();

        var freezes = repository.GetFreezesForSubscriptions(new[] { eriksSubscription.Id });

        var freeze = freezes.Single();
        Assert.That(freeze.StartDate, Is.EqualTo(new DateOnly(2026, 1, 10)));
        Assert.That(freeze.EndDate, Is.EqualTo(new DateOnly(2026, 1, 20)));
    }

    [Test]
    public void GetFreezesForSubscriptions_returns_nothing_for_annas_unfrozen_subscription()
    {
        var repository = new MemberRepository(FixtureDatabasePath());
        var annasSubscription = repository.GetSubscriptionsForMember(1).Single();

        var freezes = repository.GetFreezesForSubscriptions(new[] { annasSubscription.Id });

        Assert.That(freezes, Is.Empty);
    }

    [Test]
    public void GetFreezesForSubscriptions_with_no_ids_queries_nothing_and_returns_empty()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var freezes = repository.GetFreezesForSubscriptions(Array.Empty<int>());

        Assert.That(freezes, Is.Empty);
    }
}
