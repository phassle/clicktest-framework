namespace FrontDesk.Core;

/// <summary>
/// AC3's pure decision (Spec 40, "Check in a member"): "A check-in is
/// granted only when the member status is Active and the subscription
/// status is Active or Cancelling. Otherwise it is denied ... with the
/// reason: 'Member is blocked', 'Member has left', 'Subscription is frozen'
/// or 'No active subscription'." Member status is checked first, so a
/// Blocked or Former member gets a member-shaped reason even when their
/// subscription status would also deny them (AS-11: Maria Ek is Blocked
/// with an Active subscription, and shows "Member is blocked", not a
/// subscription reason) -- the same data-access-free, in-memory split
/// <see cref="SubscriptionStatusResolver"/> already uses for AC2. The
/// "already checked in today" guard and recording the access event are a
/// separate, repository-backed concern (<see cref="CheckInService"/>): this
/// resolver never reads or writes anything.
/// </summary>
public static class CheckInResolver
{
    public static CheckInOutcome Resolve(MemberStatus memberStatus, SubscriptionStatusResult subscriptionStatus)
    {
        switch (memberStatus)
        {
            case MemberStatus.Blocked:
                return CheckInOutcome.Denied("Member is blocked");
            case MemberStatus.Former:
                return CheckInOutcome.Denied("Member has left");
        }

        return subscriptionStatus.Kind switch
        {
            SubscriptionStatusKind.Active => CheckInOutcome.Granted,
            SubscriptionStatusKind.Cancelling => CheckInOutcome.Granted,
            SubscriptionStatusKind.Frozen => CheckInOutcome.Denied("Subscription is frozen"),
            SubscriptionStatusKind.NoActiveSubscription => CheckInOutcome.Denied("No active subscription"),
            _ => throw new InvalidOperationException($"Unknown subscription status kind '{subscriptionStatus.Kind}'."),
        };
    }
}
