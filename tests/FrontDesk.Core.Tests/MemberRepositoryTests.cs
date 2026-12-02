using FrontDesk.Core;
using NUnit.Framework;

namespace FrontDesk.Core.Tests;

/// <summary>
/// MemberRepository is the data-access seam: it reads beefcake's SQLite file
/// directly, with plain SQL and no ORM (Spec 40, "The front desk app";
/// ticket 28). These tests run against the real checked-in fixture
/// (fixtures/front-desk/front-desk.db, documented in NOTE.md beside it) --
/// the same file a Click test copies and the app opens -- rather than a
/// database built only for this test, so a change to schema.sql or seed.sql
/// that breaks the mapping shows up here, with no Desktop session needed.
/// </summary>
[TestFixture]
public class MemberRepositoryTests
{
    private static string FixtureDatabasePath()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, "fixtures", "front-desk", "front-desk.db");
            if (File.Exists(candidate))
            {
                return candidate;
            }
            dir = dir.Parent;
        }
        throw new FileNotFoundException("Could not find fixtures/front-desk/front-desk.db by walking up from " + AppContext.BaseDirectory);
    }

    [Test]
    public void GetAllMembers_returns_every_row_in_the_fixture()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var members = repository.GetAllMembers();

        Assert.That(members.Count, Is.EqualTo(9));
    }

    [Test]
    public void GetAllMembers_maps_the_cast_members_name_and_status()
    {
        var repository = new MemberRepository(FixtureDatabasePath());

        var members = repository.GetAllMembers();

        var anna = members.Single(m => m.Name == "Anna Lindqvist");
        Assert.That(anna.Status, Is.EqualTo(MemberStatus.Active));

        var maria = members.Single(m => m.Name == "Maria Ek");
        Assert.That(maria.Status, Is.EqualTo(MemberStatus.Blocked));

        var zara = members.Single(m => m.Name == "Zara Ziegler");
        Assert.That(zara.Status, Is.EqualTo(MemberStatus.Former));
    }
}
