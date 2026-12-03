namespace FrontDesk.Core.Tests;

/// <summary>
/// A writable copy of the checked-in fixture (fixtures/front-desk/front-desk.db),
/// for the one handful of <see cref="MemberRepository"/> tests that write
/// access events (AC3) -- never the checked-in file itself (Spec 40's
/// acceptance criterion: "A check-in writes to the test's own copy of the
/// fixture, never to the checked-in file"), the same rule
/// tests/FrontDesk.ClickTests/Shared/FixtureDatabase.cs already follows for
/// the Click tests. Every other test in this project
/// (<see cref="MemberRepositoryTests"/>, read-only) uses the checked-in file
/// directly, so a change to schema.sql/seed.sql that breaks the mapping
/// shows up there.
/// </summary>
public static class TestFixtureDatabase
{
    private const string FixtureRelativePath = "fixtures/front-desk/front-desk.db";

    /// <summary>Copies the checked-in fixture to a new temporary file and returns its path. The caller owns deleting it.</summary>
    public static string CopyToTempFile()
    {
        var sourcePath = ResolveSourcePath();
        var tempPath = Path.Combine(Path.GetTempPath(), $"front-desk-core-tests-{Guid.NewGuid():N}.db");
        File.Copy(sourcePath, tempPath, overwrite: true);
        return tempPath;
    }

    private static string ResolveSourcePath()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, FixtureRelativePath);
            if (File.Exists(candidate))
            {
                return candidate;
            }
            dir = dir.Parent;
        }

        throw new FileNotFoundException("Could not find " + FixtureRelativePath + " by walking up from " + AppContext.BaseDirectory);
    }
}
