namespace TrivialApp.ClickTests.Shared;

/// <summary>
/// Finds the trivial app's built .exe. The project reference to TrivialApp
/// copies it next to this test project's own output, so the default is the
/// test binary's own directory. TRIVIALAPP_EXE overrides it for a build
/// layout this does not anticipate.
/// </summary>
public static class TrivialAppLocator
{
    private const string EnvironmentVariableName = "TRIVIALAPP_EXE";
    private const string ExeFileName = "TrivialApp.exe";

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
