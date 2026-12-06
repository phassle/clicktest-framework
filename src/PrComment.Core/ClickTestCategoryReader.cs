using System.Text.RegularExpressions;

namespace PrComment.Core;

/// <summary>
/// Reads the category half of ticket 29's binding rule ("A Click test
/// carries the category Spec-&lt;n&gt;") directly out of a Click test
/// class's own C# source text, line by line, rather than out of the TRX
/// report: a real TRX produced by this repo's own CI carries none of
/// NUnit's [Category] information at all (confirmed live while building
/// ticket 47, both against a real hosted-runner run and a local
/// reproduction -- see docs/adr/0008-pr-comment-per-scenario.md and
/// <see cref="TrxReader"/>). This mirrors the exact shape every Click test
/// file already follows (ticket 29's own example,
/// tests/FrontDesk.ClickTests/FrontDeskClickTests.cs): one or more
/// class-level [Category(...)] attributes, each applying to every
/// [Test]-attributed method inside that class.
/// </summary>
public static class ClickTestCategoryReader
{
    private static readonly Regex CategoryAttribute = new(
        @"\[Category\(\s*""(?<name>[^""]+)""\s*\)\]",
        RegexOptions.Compiled);

    private static readonly Regex ClassDeclaration = new(
        @"^\s*(?:(?:public|internal|private|protected)\s+)*(?:sealed\s+|abstract\s+|partial\s+)*class\s+\w+",
        RegexOptions.Compiled);

    private static readonly Regex TestAttribute = new(
        @"^\s*\[Test(?:\]|\()",
        RegexOptions.Compiled);

    private static readonly Regex MethodDeclaration = new(
        @"^\s*(?:(?:public|private|protected|internal)\s+)*(?:async\s+)?void\s+(?<name>\w+)\s*\(",
        RegexOptions.Compiled);

    public static IReadOnlyDictionary<string, IReadOnlyList<string>> Read(string sourceText)
    {
        var result = new Dictionary<string, IReadOnlyList<string>>();
        var pendingCategories = new List<string>();
        var currentClassCategories = new List<string>();
        var pendingIsTest = false;

        foreach (var rawLine in (sourceText ?? string.Empty).Replace("\r\n", "\n").Split('\n'))
        {
            var categoryMatches = CategoryAttribute.Matches(rawLine);
            if (categoryMatches.Count > 0)
            {
                foreach (Match categoryMatch in categoryMatches)
                {
                    pendingCategories.Add(categoryMatch.Groups["name"].Value);
                }
                continue;
            }

            if (ClassDeclaration.IsMatch(rawLine))
            {
                currentClassCategories = new List<string>(pendingCategories);
                pendingCategories.Clear();
                continue;
            }

            if (TestAttribute.IsMatch(rawLine))
            {
                pendingIsTest = true;
                continue;
            }

            var methodMatch = MethodDeclaration.Match(rawLine);
            if (methodMatch.Success)
            {
                if (pendingIsTest)
                {
                    result[methodMatch.Groups["name"].Value] = new List<string>(currentClassCategories);
                }
                pendingIsTest = false;
            }
        }

        return result;
    }
}
