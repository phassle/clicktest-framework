namespace FrontDesk.Core;

/// <summary>Which of AC2's four shapes a member's subscription status took.</summary>
public enum SubscriptionStatusKind
{
    Active,
    Frozen,
    Cancelling,
    NoActiveSubscription,
}

/// <summary>
/// AC2's single shown value, plus the end date a "Cancelling" status
/// carries. <see cref="EndDate"/> is set only for <see cref="SubscriptionStatusKind.Cancelling"/>.
/// </summary>
public sealed record SubscriptionStatusResult(SubscriptionStatusKind Kind, DateOnly? EndDate)
{
    public static readonly SubscriptionStatusResult NoActiveSubscription =
        new(SubscriptionStatusKind.NoActiveSubscription, null);

    /// <summary>Exactly the text AC2's table says the app shows.</summary>
    public string DisplayText => Kind switch
    {
        SubscriptionStatusKind.Active => "Active",
        SubscriptionStatusKind.Frozen => "Frozen",
        SubscriptionStatusKind.Cancelling => $"Cancelling, ends {EndDate:yyyy-MM-dd}",
        SubscriptionStatusKind.NoActiveSubscription => "No active subscription",
        _ => throw new InvalidOperationException($"Unknown subscription status kind '{Kind}'."),
    };
}

/// <summary>
/// AC2 (Spec 40, "See a member's subscription status"): a member's logic
/// behind the form, built with TDD as a unit test that needs no Desktop
/// session. A pure function over in-memory <see cref="Subscription"/> and
/// <see cref="Freeze"/> lists -- <see cref="MemberRepository"/> is the
/// separate seam that loads them from the fixture database, the same split
/// <see cref="MemberSearch"/> already uses for AC1.
/// </summary>
public static class SubscriptionStatusResolver
{
    /// <summary>
    /// "With several subscriptions, the first row that applies wins": walks
    /// <paramref name="subscriptions"/> in the order given (DB row order,
    /// i.e. by id -- <see cref="MemberRepository.GetSubscriptionsForMember"/>
    /// guarantees that order) and returns the first one that applies.
    /// A pending or cancelled subscription never applies; an active one
    /// always applies (as Active or Frozen); a cancelling one applies only
    /// while its end date is today or later. No subscription applying at
    /// all -- including no subscriptions, or none past this member's
    /// cast -- falls through to "No active subscription".
    /// </summary>
    public static SubscriptionStatusResult Resolve(
        IReadOnlyList<Subscription> subscriptions,
        IReadOnlyList<Freeze> freezes,
        DateOnly today)
    {
        foreach (var subscription in subscriptions)
        {
            if (subscription.State == SubscriptionState.Active)
            {
                var frozen = freezes.Any(freeze =>
                    freeze.SubscriptionId == subscription.Id &&
                    freeze.StartDate <= today &&
                    today <= freeze.EndDate);

                return new SubscriptionStatusResult(
                    frozen ? SubscriptionStatusKind.Frozen : SubscriptionStatusKind.Active,
                    null);
            }

            if (subscription.State == SubscriptionState.Cancelling &&
                subscription.EndDate is { } endDate &&
                endDate >= today)
            {
                return new SubscriptionStatusResult(SubscriptionStatusKind.Cancelling, endDate);
            }
        }

        return SubscriptionStatusResult.NoActiveSubscription;
    }
}
