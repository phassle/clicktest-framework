using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// AC3 (Spec 40, "Check in a member"): "A check-in is granted only when the
/// member status is Active and the subscription status is Active or
/// Cancelling. ... Otherwise it is denied ... with the reason: 'Member is
/// blocked', 'Member has left', 'Subscription is frozen' or 'No active
/// subscription'." The seam under test is <see cref="CheckInResolver.Resolve"/>
/// alone, a pure function over a <see cref="MemberStatus"/> and a
/// <see cref="SubscriptionStatusResult"/> -- it needs no Desktop session and
/// no SQLite file, the same split <see cref="SubscriptionStatusResolver"/>
/// already uses. Recording the access event and the "already checked in
/// today" guard are a separate, repository-backed seam
/// (<see cref="CheckInServiceTests"/>).
/// </summary>
[TestFixture]
public class CheckInResolverTests
{
    private static readonly SubscriptionStatusResult Active =
        new(SubscriptionStatusKind.Active, null);

    private static readonly SubscriptionStatusResult Cancelling =
        new(SubscriptionStatusKind.Cancelling, new DateOnly(2026, 1, 31));

    private static readonly SubscriptionStatusResult Frozen =
        new(SubscriptionStatusKind.Frozen, null);

    [Test]
    public void A_blocked_member_is_denied_even_with_an_active_subscription()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Blocked, Active);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Member is blocked"));
    }

    [Test]
    public void A_former_member_is_denied_even_with_an_active_subscription()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Former, Active);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Member has left"));
    }

    [Test]
    public void An_active_member_with_an_active_subscription_is_granted()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Active, Active);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Granted));
        Assert.That(outcome.DisplayText, Is.EqualTo("Checked in"));
    }

    [Test]
    public void An_active_member_with_a_cancelling_subscription_is_granted()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Active, Cancelling);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Granted));
    }

    [Test]
    public void An_active_member_with_a_frozen_subscription_is_denied()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Active, Frozen);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Subscription is frozen"));
    }

    [Test]
    public void An_active_member_with_no_active_subscription_is_denied()
    {
        var outcome = CheckInResolver.Resolve(MemberStatus.Active, SubscriptionStatusResult.NoActiveSubscription);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: No active subscription"));
    }
}
