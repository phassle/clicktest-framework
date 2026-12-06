using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// AC2 (Spec 40): "For the selected member the app shows exactly one
/// subscription status. With several subscriptions, the first row that
/// applies wins." The seam under test is
/// <see cref="SubscriptionStatusResolver.Resolve"/> alone, a pure function
/// over in-memory <see cref="Subscription"/>/<see cref="Freeze"/> lists --
/// it needs no Desktop session and no SQLite file, so the data-access seam
/// (<see cref="MemberRepository"/>) is tested separately
/// (<see cref="MemberRepositoryTests"/>). Every row of AC2's table, plus
/// the three rules the Spec lists as "covered by unit tests, not by a Click
/// test".
/// </summary>
[TestFixture]
public class SubscriptionStatusResolverTests
{
    private static readonly DateOnly Today = new(2026, 1, 15);

    [Test]
    public void An_active_subscription_with_no_freeze_shows_active()
    {
        var subscriptions = new[] { new Subscription(1, 1, SubscriptionState.Active, new DateOnly(2025, 1, 1), null) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Active));
        Assert.That(result.DisplayText, Is.EqualTo("Active"));
    }

    [Test]
    public void An_active_subscription_with_a_freeze_covering_today_shows_frozen()
    {
        var subscriptions = new[] { new Subscription(2, 2, SubscriptionState.Active, new DateOnly(2025, 1, 1), null) };
        var freezes = new[] { new Freeze(1, 2, new DateOnly(2026, 1, 10), new DateOnly(2026, 1, 20)) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, freezes, Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Frozen));
        Assert.That(result.DisplayText, Is.EqualTo("Frozen"));
    }

    [Test]
    public void A_freeze_that_does_not_cover_today_leaves_the_subscription_active()
    {
        var subscriptions = new[] { new Subscription(2, 2, SubscriptionState.Active, new DateOnly(2025, 1, 1), null) };
        var freezes = new[] { new Freeze(1, 2, new DateOnly(2025, 12, 1), new DateOnly(2025, 12, 31)) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, freezes, Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Active));
    }

    [Test]
    public void A_cancelling_subscription_whose_end_date_is_today_shows_cancelling_with_that_date()
    {
        var subscriptions = new[] { new Subscription(3, 3, SubscriptionState.Cancelling, new DateOnly(2024, 1, 1), Today) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Cancelling));
        Assert.That(result.DisplayText, Is.EqualTo("Cancelling, ends 2026-01-15"));
    }

    [Test]
    public void A_cancelling_subscription_whose_end_date_is_in_the_future_shows_cancelling_with_that_date()
    {
        var subscriptions = new[] { new Subscription(3, 3, SubscriptionState.Cancelling, new DateOnly(2024, 1, 1), new DateOnly(2026, 1, 31)) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Cancelling));
        Assert.That(result.DisplayText, Is.EqualTo("Cancelling, ends 2026-01-31"));
    }

    [Test]
    public void A_cancelling_subscription_whose_end_date_has_passed_shows_no_active_subscription()
    {
        var subscriptions = new[] { new Subscription(3, 3, SubscriptionState.Cancelling, new DateOnly(2024, 1, 1), new DateOnly(2026, 1, 14)) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.NoActiveSubscription));
        Assert.That(result.DisplayText, Is.EqualTo("No active subscription"));
    }

    [Test]
    public void No_subscriptions_at_all_shows_no_active_subscription()
    {
        var result = SubscriptionStatusResolver.Resolve(Array.Empty<Subscription>(), Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.NoActiveSubscription));
    }

    [TestCase(SubscriptionState.Pending)]
    [TestCase(SubscriptionState.Cancelled)]
    public void A_pending_or_cancelled_subscription_shows_no_active_subscription(SubscriptionState state)
    {
        var subscriptions = new[] { new Subscription(4, 4, state, new DateOnly(2025, 1, 1), null) };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.NoActiveSubscription));
    }

    [Test]
    public void With_several_subscriptions_the_first_row_that_applies_wins()
    {
        // The first (lowest id / DB row order) is a cancelled one that does
        // not apply; the second applies (active) and must win even though a
        // later, also-applicable row exists.
        var subscriptions = new[]
        {
            new Subscription(10, 7, SubscriptionState.Cancelled, new DateOnly(2024, 1, 1), new DateOnly(2024, 6, 1)),
            new Subscription(11, 7, SubscriptionState.Active, new DateOnly(2025, 1, 1), null),
            new Subscription(12, 7, SubscriptionState.Cancelling, new DateOnly(2023, 1, 1), new DateOnly(2027, 1, 1)),
        };

        var result = SubscriptionStatusResolver.Resolve(subscriptions, Array.Empty<Freeze>(), Today);

        Assert.That(result.Kind, Is.EqualTo(SubscriptionStatusKind.Active));
    }
}
