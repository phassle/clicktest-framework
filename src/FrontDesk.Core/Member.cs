namespace FrontDesk.Core;

/// <summary>
/// Whether a person may use the gym at all (GLOSSARY.md, "Member status").
/// Names match beefcake's own values (lowercased in its schema: "active",
/// "blocked", "former" -- see docs/research/beefcake-platform.md) so that
/// <see cref="MemberRepository"/>'s mapping is a direct, obvious one.
/// </summary>
public enum MemberStatus
{
    Active,
    Blocked,
    Former,
}

/// <summary>One row the front desk app can show: a member's id, name and member status.</summary>
public sealed record Member(int Id, string Name, MemberStatus Status);
