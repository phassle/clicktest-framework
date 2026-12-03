namespace FrontDesk.Core;

/// <summary>
/// A subscription's own lifecycle state (GLOSSARY.md, "Subscription status"
/// is the *shown* value AC2 computes from this -- not the same vocabulary).
/// Names match beefcake's own values (lowercased in its schema -- see
/// docs/research/beefcake-platform.md), the same convention
/// <see cref="MemberStatus"/> already follows.
/// </summary>
public enum SubscriptionState
{
    Pending,
    Active,
    Cancelling,
    Cancelled,
}

/// <summary>
/// One subscription row for a member. <see cref="EndDate"/> is null for a
/// subscription with no end date on record (an active or pending one, in
/// practice); a cancelling subscription always carries one in the fixture,
/// but the type does not assume that.
/// </summary>
public sealed record Subscription(int Id, int MemberId, SubscriptionState State, DateOnly StartDate, DateOnly? EndDate);

/// <summary>
/// A freeze on one subscription: the inclusive date range (Spec 40, AC2)
/// during which that subscription does not count as plain "Active".
/// </summary>
public sealed record Freeze(int Id, int SubscriptionId, DateOnly StartDate, DateOnly EndDate);
