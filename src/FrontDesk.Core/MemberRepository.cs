using Microsoft.Data.Sqlite;

namespace FrontDesk.Core;

/// <summary>
/// Reads beefcake's SQLite file directly, with plain SQL and no ORM (Spec
/// 40, "The front desk app"; ticket 28). The data-access seam: everything
/// above this (<see cref="MemberSearch"/>) works on plain in-memory
/// <see cref="Member"/> lists and is tested without a database at all.
/// </summary>
public sealed class MemberRepository
{
    private readonly string _connectionString;
    private readonly string _writeConnectionString;

    public MemberRepository(string databasePath)
    {
        _connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = databasePath,
            Mode = SqliteOpenMode.ReadOnly,
        }.ToString();

        // The one write this class does (RecordAccessEvent, AC3) needs its
        // own ReadWrite connection string; every read above stays ReadOnly,
        // so only check-in's own recording can ever write through this
        // class -- and Spec 40 ("A check-in writes to the test's own copy of
        // the fixture, never to the checked-in file") is kept by the caller
        // always constructing this class with a copy (ClickTestBase/
        // FixtureDatabase), never the checked-in fixtures/front-desk/front-desk.db
        // itself.
        _writeConnectionString = new SqliteConnectionStringBuilder
        {
            DataSource = databasePath,
            Mode = SqliteOpenMode.ReadWrite,
        }.ToString();
    }

    /// <summary>Every member in the database, whatever their member status (AC1).</summary>
    public IReadOnlyList<Member> GetAllMembers()
    {
        using var connection = new SqliteConnection(_connectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "SELECT id, name, status FROM members";

        using var reader = command.ExecuteReader();
        var members = new List<Member>();
        while (reader.Read())
        {
            var id = reader.GetInt32(0);
            var name = reader.GetString(1);
            var status = ParseStatus(reader.GetString(2));
            members.Add(new Member(id, name, status));
        }

        return members;
    }

    private static MemberStatus ParseStatus(string raw) => raw switch
    {
        "active" => MemberStatus.Active,
        "blocked" => MemberStatus.Blocked,
        "former" => MemberStatus.Former,
        _ => throw new InvalidDataException($"Unknown member status '{raw}' in the database."),
    };

    /// <summary>
    /// Every subscription for one member, ordered by id -- the DB row order
    /// AC2's "the first row that applies wins" relies on
    /// (<see cref="SubscriptionStatusResolver.Resolve"/>).
    /// </summary>
    public IReadOnlyList<Subscription> GetSubscriptionsForMember(int memberId)
    {
        using var connection = new SqliteConnection(_connectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText =
            "SELECT id, member_id, status, start_date, end_date FROM subscriptions WHERE member_id = @memberId ORDER BY id";
        command.Parameters.AddWithValue("@memberId", memberId);

        using var reader = command.ExecuteReader();
        var subscriptions = new List<Subscription>();
        while (reader.Read())
        {
            var id = reader.GetInt32(0);
            var subscriptionMemberId = reader.GetInt32(1);
            var state = ParseSubscriptionState(reader.GetString(2));
            var startDate = DateOnly.Parse(reader.GetString(3));
            var endDate = reader.IsDBNull(4) ? (DateOnly?)null : DateOnly.Parse(reader.GetString(4));
            subscriptions.Add(new Subscription(id, subscriptionMemberId, state, startDate, endDate));
        }

        return subscriptions;
    }

    /// <summary>
    /// Every freeze on any of the given subscriptions. Takes no query at
    /// all for an empty list, so a member with no subscriptions never
    /// touches the database a second time for freezes.
    /// </summary>
    public IReadOnlyList<Freeze> GetFreezesForSubscriptions(IReadOnlyList<int> subscriptionIds)
    {
        if (subscriptionIds.Count == 0)
        {
            return Array.Empty<Freeze>();
        }

        using var connection = new SqliteConnection(_connectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        var parameterNames = subscriptionIds.Select((_, index) => $"@id{index}").ToArray();
        command.CommandText =
            $"SELECT id, subscription_id, start_date, end_date FROM freezes WHERE subscription_id IN ({string.Join(",", parameterNames)}) ORDER BY id";
        for (var index = 0; index < subscriptionIds.Count; index++)
        {
            command.Parameters.AddWithValue(parameterNames[index], subscriptionIds[index]);
        }

        using var reader = command.ExecuteReader();
        var freezes = new List<Freeze>();
        while (reader.Read())
        {
            var id = reader.GetInt32(0);
            var subscriptionId = reader.GetInt32(1);
            var startDate = DateOnly.Parse(reader.GetString(2));
            var endDate = DateOnly.Parse(reader.GetString(3));
            freezes.Add(new Freeze(id, subscriptionId, startDate, endDate));
        }

        return freezes;
    }

    private static SubscriptionState ParseSubscriptionState(string raw) => raw switch
    {
        "pending" => SubscriptionState.Pending,
        "active" => SubscriptionState.Active,
        "cancelling" => SubscriptionState.Cancelling,
        "cancelled" => SubscriptionState.Cancelled,
        _ => throw new InvalidDataException($"Unknown subscription status '{raw}' in the database."),
    };

    /// <summary>
    /// Whether this member already has a granted check-in recorded for this
    /// day (AC3: "A second check-in of the same member on the same day is
    /// refused"). A denied check-in, or a granted one on a different day,
    /// does not count.
    /// </summary>
    public bool HasGrantedCheckInOn(int memberId, DateOnly day)
    {
        using var connection = new SqliteConnection(_connectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText =
            "SELECT 1 FROM access_events WHERE member_id = @memberId AND day = @day AND result = 'granted' LIMIT 1";
        command.Parameters.AddWithValue("@memberId", memberId);
        command.Parameters.AddWithValue("@day", day.ToString("yyyy-MM-dd"));

        using var reader = command.ExecuteReader();
        return reader.Read();
    }

    /// <summary>
    /// The day of this member's most recent granted check-in, or null when
    /// they have never been granted one (the Scenario's "the last check-in
    /// for ... shows ..."). A denied check-in is never returned.
    /// </summary>
    public DateOnly? GetLastGrantedCheckInDay(int memberId)
    {
        using var connection = new SqliteConnection(_connectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText =
            "SELECT MAX(day) FROM access_events WHERE member_id = @memberId AND result = 'granted'";
        command.Parameters.AddWithValue("@memberId", memberId);

        var result = command.ExecuteScalar();
        return result is null or DBNull ? null : DateOnly.ParseExact((string)result, "yyyy-MM-dd");
    }

    /// <summary>
    /// Records one access event (AC3: "Both a granted and a denied check-in
    /// are recorded as an access event with the source front_desk, the
    /// result and the reason."). The one write this class makes; every read
    /// above it opens a separate, ReadOnly connection, so only this method
    /// can ever write through <see cref="MemberRepository"/>. <paramref name="result"/>
    /// is "granted" or "denied"; <paramref name="reason"/> is null for a
    /// granted check-in.
    /// </summary>
    public void RecordAccessEvent(int memberId, DateOnly day, string result, string? reason)
    {
        using var connection = new SqliteConnection(_writeConnectionString);
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText =
            "INSERT INTO access_events (tenant_id, member_id, at, day, result, reason, source) " +
            "SELECT tenant_id, @memberId, @at, @day, @result, @reason, 'front_desk' FROM members WHERE id = @memberId";
        command.Parameters.AddWithValue("@memberId", memberId);
        command.Parameters.AddWithValue("@at", $"{day:yyyy-MM-dd}T00:00:00Z");
        command.Parameters.AddWithValue("@day", day.ToString("yyyy-MM-dd"));
        command.Parameters.AddWithValue("@result", result);
        command.Parameters.AddWithValue("@reason", (object?)reason ?? DBNull.Value);

        command.ExecuteNonQuery();
    }
}
