using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// AC3 (Spec 40, "Check in a member"): the one data-access seam these rules
/// need -- recording an access event, and reading it back to answer "was
/// this member already granted a check-in today" and "when was their last
/// granted check-in". Every test here runs against its own temporary copy of
/// the checked-in fixture (<see cref="TestFixtureDatabase"/>), never the
/// checked-in file itself, since these are the only
/// <see cref="MemberRepository"/> tests that write.
/// </summary>
[TestFixture]
public class MemberRepositoryAccessEventsTests
{
    private string _dbPath = null!;
    private MemberRepository _repository = null!;

    [SetUp]
    public void CopyFixture()
    {
        _dbPath = TestFixtureDatabase.CopyToTempFile();
        _repository = new MemberRepository(_dbPath);
    }

    [TearDown]
    public void DeleteFixtureCopy()
    {
        File.Delete(_dbPath);
    }

    [Test]
    public void A_member_with_no_access_events_has_no_granted_check_in_today()
    {
        var hasCheckedIn = _repository.HasGrantedCheckInOn(1, new DateOnly(2026, 1, 15));

        Assert.That(hasCheckedIn, Is.False);
    }

    [Test]
    public void Recording_a_granted_access_event_makes_HasGrantedCheckInOn_true_for_that_day()
    {
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 15), "granted", null);

        var hasCheckedIn = _repository.HasGrantedCheckInOn(1, new DateOnly(2026, 1, 15));

        Assert.That(hasCheckedIn, Is.True);
    }

    [Test]
    public void Recording_a_denied_access_event_does_not_count_as_a_granted_check_in()
    {
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 15), "denied", "Subscription is frozen");

        var hasCheckedIn = _repository.HasGrantedCheckInOn(1, new DateOnly(2026, 1, 15));

        Assert.That(hasCheckedIn, Is.False);
    }

    [Test]
    public void A_granted_access_event_on_a_different_day_does_not_count_as_todays_check_in()
    {
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 14), "granted", null);

        var hasCheckedIn = _repository.HasGrantedCheckInOn(1, new DateOnly(2026, 1, 15));

        Assert.That(hasCheckedIn, Is.False);
    }

    [Test]
    public void A_member_with_no_access_events_has_no_last_granted_check_in_day()
    {
        var lastDay = _repository.GetLastGrantedCheckInDay(1);

        Assert.That(lastDay, Is.Null);
    }

    [Test]
    public void GetLastGrantedCheckInDay_returns_the_most_recent_granted_day()
    {
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 10), "granted", null);
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 15), "granted", null);

        var lastDay = _repository.GetLastGrantedCheckInDay(1);

        Assert.That(lastDay, Is.EqualTo(new DateOnly(2026, 1, 15)));
    }

    [Test]
    public void GetLastGrantedCheckInDay_ignores_denied_events()
    {
        _repository.RecordAccessEvent(1, new DateOnly(2026, 1, 15), "denied", "Subscription is frozen");

        var lastDay = _repository.GetLastGrantedCheckInDay(1);

        Assert.That(lastDay, Is.Null);
    }
}
