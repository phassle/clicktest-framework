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
}
