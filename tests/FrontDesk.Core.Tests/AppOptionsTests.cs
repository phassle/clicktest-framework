using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// "The app takes --database &lt;path&gt; and --today &lt;YYYY-MM-DD&gt;"
/// (Spec 40, "The front desk app"). Pure argument parsing, the seam
/// Program.Main hands straight to AppOptions.Parse.
/// </summary>
[TestFixture]
public class AppOptionsTests
{
    [Test]
    public void Database_path_is_required()
    {
        var ex = Assert.Throws<ArgumentException>(
            new Action(() => AppOptions.Parse(Array.Empty<string>())));
        Assert.That(ex!.Message, Does.Contain("--database"));
    }

    [Test]
    public void Database_path_alone_uses_the_system_clock()
    {
        var options = AppOptions.Parse(new[] { "--database", "/tmp/front-desk.db" });

        Assert.That(options.DatabasePath, Is.EqualTo("/tmp/front-desk.db"));
        Assert.That(options.Clock, Is.TypeOf<SystemClock>());
    }

    [Test]
    public void Today_overrides_the_clock_with_a_fixed_date()
    {
        var options = AppOptions.Parse(new[] { "--database", "/tmp/front-desk.db", "--today", "2026-01-15" });

        Assert.That(options.Clock.Today, Is.EqualTo(new DateOnly(2026, 1, 15)));
    }

    [Test]
    public void The_order_of_the_two_flags_does_not_matter()
    {
        var options = AppOptions.Parse(new[] { "--today", "2026-01-15", "--database", "/tmp/front-desk.db" });

        Assert.That(options.DatabasePath, Is.EqualTo("/tmp/front-desk.db"));
        Assert.That(options.Clock.Today, Is.EqualTo(new DateOnly(2026, 1, 15)));
    }

    [Test]
    public void A_malformed_today_is_rejected()
    {
        var ex = Assert.Throws<ArgumentException>(new Action(() =>
            AppOptions.Parse(new[] { "--database", "/tmp/front-desk.db", "--today", "15/01/2026" })));
        Assert.That(ex!.Message, Does.Contain("--today"));
    }

    [Test]
    public void An_unknown_flag_is_rejected()
    {
        var ex = Assert.Throws<ArgumentException>(new Action(() =>
            AppOptions.Parse(new[] { "--database", "/tmp/front-desk.db", "--bogus" })));
        Assert.That(ex!.Message, Does.Contain("--bogus"));
    }

    [Test]
    public void A_flag_missing_its_value_is_rejected()
    {
        var ex = Assert.Throws<ArgumentException>(
            new Action(() => AppOptions.Parse(new[] { "--database" })));
        Assert.That(ex!.Message, Does.Contain("--database"));
    }
}
