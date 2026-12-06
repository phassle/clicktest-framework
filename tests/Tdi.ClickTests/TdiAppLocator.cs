namespace Tdi.ClickTests;

/// <summary>
/// Where TDI's .exe is on the Target. TDI is built from its own repo, by
/// hand, outside `clicktest run` (learnings/2026-12-06-tdi-build-on-the-target.md),
/// so the Click tests start the build already there. TDI_EXE overrides the
/// path, for a Target with another layout.
/// </summary>
public static class TdiAppLocator
{
    private const string EnvironmentVariableName = "TDI_EXE";

    private const string DefaultPath =
        @"C:\Source\timeXtender\timeXtender-saas-data-integration\DataManager\bin\x64\Debug\timeXtender.exe";

    public static string ResolveExePath()
    {
        var configured = Environment.GetEnvironmentVariable(EnvironmentVariableName);
        var path = string.IsNullOrWhiteSpace(configured) ? DefaultPath : configured;

        if (!File.Exists(path))
        {
            throw new FileNotFoundException(
                $"TDI's .exe is not at '{path}'. Build TDI on the Target first " +
                $"(learnings/2026-12-06-tdi-build-on-the-target.md), or set {EnvironmentVariableName}.",
                path);
        }

        return path;
    }
}
