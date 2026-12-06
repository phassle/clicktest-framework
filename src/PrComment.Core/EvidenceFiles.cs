namespace PrComment.Core;

/// <summary>
/// Finds files in a run's Evidence folder (issue #69). In `local` mode (the
/// Outer loop) a Click test's screenshot only exists inside the test
/// framework's attachment folders, several levels down
/// (<c>&lt;user&gt;_&lt;host&gt;_&lt;time&gt;/In/&lt;guid&gt;/&lt;host&gt;/</c>); in `ssh://` mode it
/// is also copied to the top of the folder. Found live on PR #70, where the
/// page looked only at the top and showed no screenshot at all.
/// </summary>
public static class EvidenceFiles
{
    /// <summary>
    /// The path of <c>&lt;methodName&gt;.png</c> among <paramref name="files"/>, at
    /// any depth; the shallowest copy when there are several. Null when none.
    /// </summary>
    public static string? FindScreenshot(IEnumerable<string> files, string methodName)
    {
        var fileName = methodName + ".png";
        return files
            .Where(path => string.Equals(Path.GetFileName(path), fileName, StringComparison.Ordinal))
            .OrderBy(path => path.Count(c => c == '/' || c == '\\'))
            .FirstOrDefault();
    }
}
