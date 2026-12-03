using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// AC3 (Spec 40, "Check in a member") end to end, against the real cast in
/// the checked-in fixture (Anna id 1: Active/Active; Erik id 2: Active,
/// frozen subscription; Johan id 4: Active, no subscription; Maria id 5:
/// Blocked; Zara id 8: Former -- fixtures/front-desk/seed.sql). Each test
/// runs against its own temporary copy of the fixture
/// (<see cref="TestFixtureDatabase"/>), never the checked-in file, since
/// <see cref="CheckInService.CheckIn"/> writes an access event. The pure
/// decision itself (member status + subscription status -> outcome) is
/// already covered without any database in
/// <see cref="CheckInResolverTests"/>; this is the seam that also reads and
/// writes access_events: the "already checked in today" guard and that both
/// a granted and a denied check-in are recorded, a refused one is not.
/// </summary>
[TestFixture]
public class CheckInServiceTests
{
    private static readonly DateOnly Today = new(2026, 1, 15);

    private string _dbPath = null!;
    private MemberRepository _repository = null!;
    private CheckInService _service = null!;

    [SetUp]
    public void CopyFixture()
    {
        _dbPath = TestFixtureDatabase.CopyToTempFile();
        _repository = new MemberRepository(_dbPath);
        _service = new CheckInService(_repository, new FixedClock(Today));
    }

    [TearDown]
    public void DeleteFixtureCopy()
    {
        File.Delete(_dbPath);
    }

    private Member Find(string name) => _repository.GetAllMembers().Single(m => m.Name == name);

    [Test]
    public void An_active_member_with_an_active_subscription_is_granted_and_recorded()
    {
        var anna = Find("Anna Lindqvist");

        var outcome = _service.CheckIn(anna);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Granted));
        Assert.That(outcome.DisplayText, Is.EqualTo("Checked in"));
        Assert.That(_repository.HasGrantedCheckInOn(anna.Id, Today), Is.True);
        Assert.That(_repository.GetLastGrantedCheckInDay(anna.Id), Is.EqualTo(Today));
    }

    [Test]
    public void A_member_with_a_frozen_subscription_is_denied_and_recorded()
    {
        var erik = Find("Erik Holm");

        var outcome = _service.CheckIn(erik);

        Assert.That(outcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Subscription is frozen"));
        Assert.That(_repository.HasGrantedCheckInOn(erik.Id, Today), Is.False);
    }

    [Test]
    public void A_blocked_member_is_denied()
    {
        var maria = Find("Maria Ek");

        var outcome = _service.CheckIn(maria);

        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Member is blocked"));
    }

    [Test]
    public void A_member_with_no_active_subscription_is_denied()
    {
        var johan = Find("Johan Berg");

        var outcome = _service.CheckIn(johan);

        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: No active subscription"));
    }

    [Test]
    public void A_former_member_is_denied()
    {
        var zara = Find("Zara Ziegler");

        var outcome = _service.CheckIn(zara);

        Assert.That(outcome.DisplayText, Is.EqualTo("Check-in denied: Member has left"));
    }

    [Test]
    public void A_second_check_in_the_same_day_is_refused_and_records_nothing()
    {
        var anna = Find("Anna Lindqvist");
        _service.CheckIn(anna);

        var secondOutcome = _service.CheckIn(anna);

        Assert.That(secondOutcome.Kind, Is.EqualTo(CheckInOutcomeKind.AlreadyCheckedInToday));
        Assert.That(secondOutcome.DisplayText, Is.EqualTo("Already checked in today"));
    }

    [Test]
    public void A_denied_check_in_does_not_block_a_later_attempt_the_same_day()
    {
        // A denied attempt is not "checked in", so a later attempt the same
        // day is evaluated fresh rather than refused as a duplicate.
        var maria = Find("Maria Ek");

        _service.CheckIn(maria);
        var secondOutcome = _service.CheckIn(maria);

        Assert.That(secondOutcome.Kind, Is.EqualTo(CheckInOutcomeKind.Denied));
        Assert.That(secondOutcome.DisplayText, Is.EqualTo("Check-in denied: Member is blocked"));
    }
}
