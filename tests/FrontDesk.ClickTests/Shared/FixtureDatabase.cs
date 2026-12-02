namespace FrontDesk.ClickTests.Shared;

/// <summary>
/// "Each Click test copies the fixture to a temporary file and starts the
/// app against the copy" (Spec 40, "The front desk app"). The source is the
/// checked-in fixture (fixtures/front-desk/front-desk.db, documented in
/// NOTE.md beside it), copied next to this test project's own output by its
/// .csproj (so a Click test needs no environment variable in the common
/// case) with FRONTDESK_FIXTURE_DB as the override for a build layout this
/// does not anticipate, the same pattern FrontDeskAppLocator uses for the
/// app's own .exe.
/// </summary>
public static class FixtureDatabase
{
    private const string EnvironmentVariableName = "FRONTDESK_FIXTURE_DB";
    private const string FixtureRelativePath = "fixtures/front-desk/front-desk.db";

    /// <summary>Copies the fixture to a new temporary file and returns its path. The caller owns deleting it.</summary>
    public static string CopyToTempFile()
    {
        var sourcePath = ResolveSourcePath();
        var tempPath = Path.Combine(Path.GetTempPath(), $"front-desk-{Guid.NewGuid():N}.db");
        File.Copy(sourcePath, tempPath, overwrite: true);
        return tempPath;
    }

    private static string ResolveSourcePath()
    {
        var overridePath = Environment.GetEnvironmentVariable(EnvironmentVariableName);
        if (!string.IsNullOrWhiteSpace(overridePath))
        {
            return overridePath;
        }

        var candidate = Path.Combine(AppContext.BaseDirectory, FixtureRelativePath);
        if (File.Exists(candidate))
        {
            return candidate;
        }

        throw new FileNotFoundException(
            $"Could not find the fixture database at '{candidate}'. " +
            $"Set {EnvironmentVariableName} to override the path.",
            candidate);
    }
}
