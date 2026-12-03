using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// "All date logic goes through one clock that --today overrides" (Spec 40,
/// "The front desk app"). <see cref="FixedClock"/> is what a Click test and
/// --today give the app; <see cref="SystemClock"/> is the one place
/// DateTime.Today is read for real, kept out of everything else so AC2/AC3's
/// freeze/cancellation logic (later tickets) can be unit-tested against a
/// fixed date.
/// </summary>
[TestFixture]
public class ClockTests
{
    [Test]
    public void FixedClock_always_reports_the_date_it_was_given()
    {
        IClock clock = new FixedClock(new DateOnly(2026, 1, 15));

        Assert.That(clock.Today, Is.EqualTo(new DateOnly(2026, 1, 15)));
    }

    [Test]
    public void SystemClock_reports_the_real_today()
    {
        IClock clock = new SystemClock();

        Assert.That(clock.Today, Is.EqualTo(DateOnly.FromDateTime(DateTime.Now)));
    }
}
