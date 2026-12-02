using System.Xml.Linq;

namespace PrComment.Core;

/// <summary>
/// Reads <c>test-results.trx</c> (docs/run-command.md, "Evidence"). A TRX
/// report keeps a test's method name and its [Category] attributes in
/// <c>TestDefinitions/UnitTest</c>, joined to its pass/fail outcome in
/// <c>Results/UnitTestResult</c> by a shared id (the definition's own
/// <c>id</c> attribute equals the result's <c>testId</c> attribute). Falls
/// back to the result's own <c>testName</c> (its last dot-separated segment)
/// with no categories when a result's definition is missing, rather than
/// throwing -- a result with no known category then simply matches no
/// Scenario (ticket 29: "CI matches on the category and the id prefix
/// only"), which is the same safe "no test" outcome an unmatched method name
/// already produces.
/// </summary>
public static class TrxReader
{
    public static IReadOnlyList<TrxTestResult> Read(string trxXml)
    {
        var document = XDocument.Parse(trxXml);
        var root = document.Root;
        if (root is null)
        {
            return Array.Empty<TrxTestResult>();
        }

        var ns = root.Name.Namespace;

        var definitionsById = new Dictionary<string, (string MethodName, IReadOnlyList<string> Categories)>();
        foreach (var unitTest in root.Descendants(ns + "UnitTest"))
        {
            var id = (string?)unitTest.Attribute("id");
            if (id is null)
            {
                continue;
            }

            var methodName = (string?)unitTest.Element(ns + "TestMethod")?.Attribute("name")
                ?? (string?)unitTest.Attribute("name")
                ?? string.Empty;

            var categories = unitTest.Element(ns + "TestCategory")?.Elements(ns + "TestCategoryItem")
                .Select(item => (string?)item.Attribute("TestCategory"))
                .Where(category => !string.IsNullOrEmpty(category))
                .Select(category => category!)
                .ToList()
                ?? new List<string>();

            definitionsById[id] = (methodName, categories);
        }

        var results = new List<TrxTestResult>();
        foreach (var unitTestResult in root.Descendants(ns + "UnitTestResult"))
        {
            var outcome = (string?)unitTestResult.Attribute("outcome") ?? "Unknown";
            var testId = (string?)unitTestResult.Attribute("testId");

            string methodName;
            IReadOnlyList<string> categories;
            if (testId is not null && definitionsById.TryGetValue(testId, out var definition))
            {
                methodName = definition.MethodName;
                categories = definition.Categories;
            }
            else
            {
                var testName = (string?)unitTestResult.Attribute("testName") ?? string.Empty;
                var lastDot = testName.LastIndexOf('.');
                methodName = lastDot >= 0 ? testName[(lastDot + 1)..] : testName;
                categories = Array.Empty<string>();
            }

            results.Add(new TrxTestResult(methodName, outcome, categories));
        }

        return results;
    }
}
