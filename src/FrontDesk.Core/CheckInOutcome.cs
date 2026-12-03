namespace FrontDesk.Core;

/// <summary>Which of AC3's three shapes a check-in attempt took.</summary>
public enum CheckInOutcomeKind
{
    Granted,
    Denied,
    AlreadyCheckedInToday,
}

/// <summary>
/// AC3's single outcome (Spec 40, "Check in a member"): granted, denied with
/// a reason, or refused because the member is already checked in today.
/// <see cref="DenialReason"/> is set only for <see cref="CheckInOutcomeKind.Denied"/>.
/// </summary>
public sealed record CheckInOutcome(CheckInOutcomeKind Kind, string? DenialReason)
{
    public static readonly CheckInOutcome Granted = new(CheckInOutcomeKind.Granted, null);

    public static readonly CheckInOutcome AlreadyCheckedInToday =
        new(CheckInOutcomeKind.AlreadyCheckedInToday, null);

    public static CheckInOutcome Denied(string reason) => new(CheckInOutcomeKind.Denied, reason);

    /// <summary>Exactly the text AC3 says the app shows.</summary>
    public string DisplayText => Kind switch
    {
        CheckInOutcomeKind.Granted => "Checked in",
        CheckInOutcomeKind.Denied => $"Check-in denied: {DenialReason}",
        CheckInOutcomeKind.AlreadyCheckedInToday => "Already checked in today",
        _ => throw new InvalidOperationException($"Unknown check-in outcome kind '{Kind}'."),
    };

    /// <summary>
    /// access_events.result for a Granted/Denied outcome (AC3: "Both a
    /// granted and a denied check-in are recorded as an access event with
    /// the source front_desk, the result and the reason."). Never called for
    /// <see cref="CheckInOutcomeKind.AlreadyCheckedInToday"/>, which records
    /// nothing at all.
    /// </summary>
    public string AccessEventResult => Kind switch
    {
        CheckInOutcomeKind.Granted => "granted",
        CheckInOutcomeKind.Denied => "denied",
        _ => throw new InvalidOperationException($"A '{Kind}' outcome is never recorded as an access event."),
    };
}
