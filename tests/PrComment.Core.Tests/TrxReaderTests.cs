using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="TrxReader"/> alone, a pure function from a TRX report's
/// XML text to a list of <see cref="TrxTestResult"/> records. The fixture
/// below is hand-built to the documented NUnit3TestAdapter/vstest TRX shape
/// (a TestDefinitions/UnitTest entry per test, carrying its TestMethod name
/// and its [Category] attributes as TestCategoryItem elements, joined to a
/// Results/UnitTestResult entry by the shared "id"/"testId" value) -- the
/// known limitation this leaves is recorded in docs/known-limitations.md:
/// this has not been checked against a TRX file this repo's own hosted
/// runner produced for real.
/// </summary>
[TestFixture]
public class TrxReaderTests
{
    private const string TwoTestsOneCategoryEach = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TestRun id="r1" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
          <Results>
            <UnitTestResult testId="t1" testListId="l1" outcome="Passed" testName="FrontDesk.ClickTests.FrontDeskClickTests.AS_1_Search_for_a_member" />
            <UnitTestResult testId="t2" testListId="l1" outcome="Failed" testName="FrontDesk.ClickTests.FrontDeskClickTests.AS_4_An_empty_search_asks_for_a_name" />
          </Results>
          <TestDefinitions>
            <UnitTest name="AS_1_Search_for_a_member" id="t1">
              <TestMethod codeBase="x" adapterTypeName="y" className="FrontDesk.ClickTests.FrontDeskClickTests" name="AS_1_Search_for_a_member" />
              <TestCategory>
                <TestCategoryItem TestCategory="Spec-40" />
              </TestCategory>
            </UnitTest>
            <UnitTest name="AS_4_An_empty_search_asks_for_a_name" id="t2">
              <TestMethod codeBase="x" adapterTypeName="y" className="FrontDesk.ClickTests.FrontDeskClickTests" name="AS_4_An_empty_search_asks_for_a_name" />
              <TestCategory>
                <TestCategoryItem TestCategory="Spec-40" />
              </TestCategory>
            </UnitTest>
          </TestDefinitions>
        </TestRun>
        """;

    [Test]
    public void Reads_the_method_name_outcome_and_category_for_each_test()
    {
        var results = TrxReader.Read(TwoTestsOneCategoryEach);

        Assert.That(results, Has.Count.EqualTo(2));

        var as1 = results.Single(r => r.MethodName == "AS_1_Search_for_a_member");
        Assert.That(as1.Outcome, Is.EqualTo("Passed"));
        Assert.That(as1.Passed, Is.True);
        Assert.That(as1.Categories, Is.EqualTo(new[] { "Spec-40" }));

        var as4 = results.Single(r => r.MethodName == "AS_4_An_empty_search_asks_for_a_name");
        Assert.That(as4.Outcome, Is.EqualTo("Failed"));
        Assert.That(as4.Passed, Is.False);
    }

    [Test]
    public void A_test_with_two_Category_attributes_carries_both_categories()
    {
        const string trx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TestRun id="r1" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
              <Results>
                <UnitTestResult testId="t1" outcome="Passed" testName="X.Y.AS_1_Search_for_a_member" />
              </Results>
              <TestDefinitions>
                <UnitTest name="AS_1_Search_for_a_member" id="t1">
                  <TestMethod className="X.Y" name="AS_1_Search_for_a_member" />
                  <TestCategory>
                    <TestCategoryItem TestCategory="Spec-40" />
                    <TestCategoryItem TestCategory="smoke" />
                  </TestCategory>
                </UnitTest>
              </TestDefinitions>
            </TestRun>
            """;

        var results = TrxReader.Read(trx);

        Assert.That(results.Single().Categories, Is.EquivalentTo(new[] { "Spec-40", "smoke" }));
    }

    [Test]
    public void A_test_with_no_Category_attribute_has_an_empty_category_list()
    {
        const string trx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TestRun id="r1" xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
              <Results>
                <UnitTestResult testId="t1" outcome="Passed" testName="X.Y.Some_test" />
              </Results>
              <TestDefinitions>
                <UnitTest name="Some_test" id="t1">
                  <TestMethod className="X.Y" name="Some_test" />
                </UnitTest>
              </TestDefinitions>
            </TestRun>
            """;

        var results = TrxReader.Read(trx);

        Assert.That(results.Single().Categories, Is.Empty);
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
