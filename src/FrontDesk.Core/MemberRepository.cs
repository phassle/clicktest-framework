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

    public MemberRepository(string databasePath)
    {
        _connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = databasePath,
            Mode = SqliteOpenMode.ReadOnly,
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
}
