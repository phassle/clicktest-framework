using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="TrxReader"/> alone, a pure function from a TRX report's
/// XML text to a list of <see cref="TrxTestResult"/> records. The first
/// fixture below is trimmed straight from a TRX this repo's own hosted
/// runner produced while building ticket 47 (`dotnet test` on
/// FrontDesk.ClickTests via NUnit3TestAdapter 6.4.0): no [Category]
/// information anywhere, and <c>testName</c> already the bare method name,
/// not a namespace-qualified one. See docs/adr/0008-pr-comment-per-scenario.md.
/// </summary>
[TestFixture]
public class TrxReaderTests
{
    private const string RealHostedRunnerShape = """
        <?xml version="1.0" encoding="utf-8"?>
        <TestRun id="60d6d4c1-1df9-4e65-8347-a3b5e9fdcc17" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
          <Results>
            <UnitTestResult executionId="319c24cd-4bba-489d-93e0-bddad8c73fc8" testId="23f4a554-a2ac-f988-4234-247e9d7cd3aa" testName="AS_6_A_blocked_member_appears_in_the_search" outcome="Passed" />
            <UnitTestResult executionId="c632ed19-30b3-47ff-b430-f79815d1b70a" testId="c38073c6-2182-b574-a68c-9b483ca0829d" testName="AS_4_An_empty_search_asks_for_a_name" outcome="Failed" />
          </Results>
          <TestDefinitions>
            <UnitTest name="AS_6_A_blocked_member_appears_in_the_search" id="23f4a554-a2ac-f988-4234-247e9d7cd3aa">
              <TestMethod className="FrontDesk.ClickTests.FrontDeskClickTests" name="AS_6_A_blocked_member_appears_in_the_search" />
            </UnitTest>
            <UnitTest name="AS_4_An_empty_search_asks_for_a_name" id="c38073c6-2182-b574-a68c-9b483ca0829d">
              <TestMethod className="FrontDesk.ClickTests.FrontDeskClickTests" name="AS_4_An_empty_search_asks_for_a_name" />
            </UnitTest>
          </TestDefinitions>
        </TestRun>
        """;

    [Test]
    public void Reads_the_method_name_and_outcome_for_each_test()
    {
        var results = TrxReader.Read(RealHostedRunnerShape);

        Assert.That(results, Has.Count.EqualTo(2));

        var as6 = results.Single(r => r.MethodName == "AS_6_A_blocked_member_appears_in_the_search");
        Assert.That(as6.Outcome, Is.EqualTo("Passed"));
        Assert.That(as6.Passed, Is.True);

        var as4 = results.Single(r => r.MethodName == "AS_4_An_empty_search_asks_for_a_name");
        Assert.That(as4.Outcome, Is.EqualTo("Failed"));
        Assert.That(as4.Passed, Is.False);
    }

    [Test]
    public void Falls_back_to_the_results_own_testName_when_there_is_no_matching_definition()
    {
        const string trx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TestRun id="r1" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
              <Results>
                <UnitTestResult testId="unknown" outcome="Passed" testName="Some.Namespace.Some_test" />
              </Results>
              <TestDefinitions />
            </TestRun>
            """;

        var results = TrxReader.Read(trx);

        Assert.That(results.Single().MethodName, Is.EqualTo("Some_test"));
    }

    [Test]
    public void An_empty_TestRun_reads_to_no_results()
    {
        const string trx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TestRun id="r1" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
              <Results />
              <TestDefinitions />
            </TestRun>
            """;

        var results = TrxReader.Read(trx);

        Assert.That(results, Is.Empty);
    }
}
