using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="ClickTestCategoryReader.Read"/> alone, a pure function
/// from a Click test file's C# source text to a method-name -> categories
/// map. Needed because a real TRX carries none of NUnit's [Category]
/// information (see TrxReaderTests and docs/adr/0008-pr-comment-per-scenario.md),
/// so the category half of ticket 29's binding rule is read from the source
/// instead. The fixture below is trimmed straight from
/// tests/FrontDesk.ClickTests/FrontDeskClickTests.cs.
/// </summary>
[TestFixture]
public class ClickTestCategoryReaderTests
{
    private const string RealClickTestFile = """
        using NUnit.Framework;
        using FrontDesk.ClickTests.Shared;

        namespace FrontDesk.ClickTests;

        [TestFixture]
        [Category("Spec-40")]
        public class FrontDeskClickTests : ClickTestBase
        {
            [Test]
            [CancelAfter(120_000)]
            public void AS_1_Search_for_a_member()
            {
                MainWindow.SearchFor("lind");
                MainWindow.WaitForResult("Anna Lindqvist", "Active");
            }

            [Test]
            [CancelAfter(120_000)]
            public void AS_4_An_empty_search_asks_for_a_name()
            {
                MainWindow.SearchFor(string.Empty);
            }

            private void NotATest_a_helper_method()
            {
            }
        }
        """;

    [Test]
    public void Every_Test_attributed_method_gets_its_classs_Category()
    {
        var categories = ClickTestCategoryReader.Read(RealClickTestFile);

        Assert.That(categories["AS_1_Search_for_a_member"], Is.EqualTo(new[] { "Spec-40" }));
        Assert.That(categories["AS_4_An_empty_search_asks_for_a_name"], Is.EqualTo(new[] { "Spec-40" }));
    }

    [Test]
    public void A_method_with_no_Test_attribute_is_not_included()
    {
        var categories = ClickTestCategoryReader.Read(RealClickTestFile);

        Assert.That(categories.ContainsKey("NotATest_a_helper_method"), Is.False);
    }

    [Test]
    public void A_class_with_two_Category_attributes_gives_both_to_every_test_in_it()
    {
        const string source = """
            [TestFixture]
            [Category("Spec-40")]
            [Category("smoke")]
            public class SomeClickTests
            {
                [Test]
                public void AS_1_Something()
                {
                }
            }
            """;

        var categories = ClickTestCategoryReader.Read(source);

        Assert.That(categories["AS_1_Something"], Is.EquivalentTo(new[] { "Spec-40", "smoke" }));
    }

    [Test]
    public void A_file_with_no_Test_attributed_methods_gives_an_empty_map()
    {
        const string source = """
            [TestFixture]
            [Category("Spec-40")]
            public class HelpersOnly
            {
                private void Helper()
                {
                }
            }
            """;

        var categories = ClickTestCategoryReader.Read(source);

        Assert.That(categories, Is.Empty);
    }
}
