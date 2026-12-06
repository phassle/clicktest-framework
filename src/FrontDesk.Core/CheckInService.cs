namespace FrontDesk.Core;

/// <summary>
/// AC3 end to end (Spec 40, "Check in a member"): orchestrates the
/// "already checked in today" guard, the subscription lookup
/// (<see cref="SubscriptionStatusResolver"/>), the pure decision
/// (<see cref="CheckInResolver"/>), and recording the access event -- the
/// same data-access-plus-pure-logic split <see cref="MemberRepository"/> and
/// <see cref="SubscriptionStatusResolver"/> already use for AC1/AC2, needed
/// here as its own class because AC3 also has to read and write
/// access_events, which a pure function over in-memory values alone cannot
/// do.
/// </summary>
public sealed class CheckInService
{
    private readonly MemberRepository _repository;
    private readonly IClock _clock;

    public CheckInService(MemberRepository repository, IClock clock)
    {
        _repository = repository;
        _clock = clock;
    }

    /// <summary>
    /// Checks the member in for today. A member already granted a check-in
    /// today is refused with nothing recorded; otherwise the decision
    /// (granted or denied) is recorded as an access event with source
    /// front_desk, the result and the reason (AC3).
    /// </summary>
    public CheckInOutcome CheckIn(Member member)
    {
        var today = _clock.Today;

        // Only a *granted* check-in blocks a second one the same day; a denied
        // attempt is not a check-in at all, so a later attempt is evaluated
        // fresh. See ADR 0011 ("Why only a granted check-in blocks a second
        // attempt") for why this reading of the Spec's ambiguous wording was
        // chosen.
        if (_repository.HasGrantedCheckInOn(member.Id, today))
        {
            return CheckInOutcome.AlreadyCheckedInToday;
        }

        var subscriptions = _repository.GetSubscriptionsForMember(member.Id);
        var freezes = _repository.GetFreezesForSubscriptions(subscriptions.Select(s => s.Id).ToArray());
        var subscriptionStatus = SubscriptionStatusResolver.Resolve(subscriptions, freezes, today);

        var outcome = CheckInResolver.Resolve(member.Status, subscriptionStatus);

        _repository.RecordAccessEvent(member.Id, today, outcome.AccessEventResult, outcome.DenialReason);

        return outcome;
    }
}
