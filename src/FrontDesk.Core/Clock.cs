namespace FrontDesk.Core;

/// <summary>
/// "All date logic goes through one clock that --today overrides" (Spec 40,
/// "The front desk app"). Every place that needs today's date -- search does
/// not, but the subscription-status and check-in logic that later tickets
/// add to this project do -- takes an <see cref="IClock"/> instead of
/// reading <see cref="DateTime.Now"/> itself.
/// </summary>
public interface IClock
{
    DateOnly Today { get; }
}

/// <summary>What a Click test and `--today` give the app: today is whatever date it is constructed with.</summary>
public sealed class FixedClock(DateOnly today) : IClock
{
    public DateOnly Today { get; } = today;
}

/// <summary>The one place the real date is read, for a run with no `--today`.</summary>
public sealed class SystemClock : IClock
{
    public DateOnly Today => DateOnly.FromDateTime(DateTime.Now);
}
