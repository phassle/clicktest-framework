namespace TrivialApp.ClickTests.Shared;

/// <summary>
/// Where a Click test writes its Evidence (screenshot, UI tree dump). The Run
/// command (a later ticket) sets CLICKTEST_EVIDENCE_DIR; outside it, Evidence
/// falls back to a local folder so the test still runs sensibly on its own.
/// </summary>
public static class ClickTestEvidence
{
    private const string EnvironmentVariableName = "CLICKTEST_EVIDENCE_DIR";
    private const string FallbackDirectoryName = "evidence";

    public static string ResolveDirectory()
    {
        var configured = Environment.GetEnvironmentVariable(EnvironmentVariableName);
        var directory = string.IsNullOrWhiteSpace(configured)
            ? Path.Combine(AppContext.BaseDirectory, FallbackDirectoryName)
            : configured;

        Directory.CreateDirectory(directory);
        return directory;
    }
}
