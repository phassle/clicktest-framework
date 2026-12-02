namespace FrontDesk.ClickTests.Shared;

/// <summary>
/// Finds the front desk app's built .exe. The project reference to FrontDesk
/// copies it next to this test project's own output, so the default is the
/// test binary's own directory. FRONTDESK_EXE overrides it for a build
/// layout this does not anticipate.
/// </summary>
public static class FrontDeskAppLocator
{
    private const string EnvironmentVariableName = "FRONTDESK_EXE";
    private const string ExeFileName = "FrontDesk.exe";

    public static string ResolveExePath()
    {
        var overridePath = Environment.GetEnvironmentVariable(EnvironmentVariableName);
        if (!string.IsNullOrWhiteSpace(overridePath))
        {
            return overridePath;
        }

        var path = Path.Combine(AppContext.BaseDirectory, ExeFileName);
        if (!File.Exists(path))
        {
            throw new FileNotFoundException(
                $"Could not find '{ExeFileName}' next to the test binaries at '{AppContext.BaseDirectory}'. " +
                $"Set {EnvironmentVariableName} to override the path.",
                path);
        }

        return path;
    }
}
