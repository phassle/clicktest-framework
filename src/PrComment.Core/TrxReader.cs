using System.Xml.Linq;

namespace PrComment.Core;

/// <summary>
/// Reads <c>test-results.trx</c> (docs/run-command.md, "Evidence"): one
/// <see cref="TrxTestResult"/> per <c>Results/UnitTestResult</c> element,
/// with its bare method name resolved either directly from the result's own
/// <c>testName</c> attribute (what a real NUnit3TestAdapter/vstest TRX
/// carries there -- confirmed live while building ticket 47) or, when a
/// result's id also has a matching <c>TestDefinitions/UnitTest</c> entry,
/// from that entry's own <c>TestMethod/@name</c> (the same value in
/// practice; kept as the more precise source when both are present).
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

        var methodNameById = new Dictionary<string, string>();
        foreach (var unitTest in root.Descendants(ns + "UnitTest"))
        {
            var id = (string?)unitTest.Attribute("id");
            if (id is null)
            {
                continue;
            }

            var methodName = (string?)unitTest.Element(ns + "TestMethod")?.Attribute("name")
                ?? (string?)unitTest.Attribute("name");
            if (methodName is not null)
            {
                methodNameById[id] = methodName;
            }
        }

        var results = new List<TrxTestResult>();
        foreach (var unitTestResult in root.Descendants(ns + "UnitTestResult"))
        {
            var outcome = (string?)unitTestResult.Attribute("outcome") ?? "Unknown";
            var testId = (string?)unitTestResult.Attribute("testId");

            string methodName;
            if (testId is not null && methodNameById.TryGetValue(testId, out var fromDefinition))
            {
                methodName = fromDefinition;
            }
            else
            {
                var testName = (string?)unitTestResult.Attribute("testName") ?? string.Empty;
                var lastDot = testName.LastIndexOf('.');
                methodName = lastDot >= 0 ? testName[(lastDot + 1)..] : testName;
            }

            results.Add(new TrxTestResult(methodName, outcome));
        }

        return results;
    }
}
