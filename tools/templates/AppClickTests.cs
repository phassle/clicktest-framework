using NUnit.Framework;

namespace {{APP}}.ClickTests;

// FILL IN: <n> in Spec-<n> is the Spec's issue number. The pull request
// comment reads this file line by line: keep [Category(...)] on its own line
// before the class, and [Test] on its own line before each public void test.
[TestFixture]
[Category("Spec-0")]
public class {{APP}}ClickTests : {{APP}}ClickTestBase
{
    // FILL IN: one test per Scenario. The method name starts with the
    // Scenario id (AS-1 is AS_1_), and the body follows its Given, When and
    // Then with no AutomationId, FlaUI call or wait: those are in the page
    // object. For example:
    //
    // [Test]
    // [CancelAfter(120_000)] // One Click test, start to finish: 2 minutes.
    // public void AS_1_Search_for_a_customer()
    // {
    //     // Given the app is open
    //
    //     // When
    //     MainWindow.SearchFor("lind");
    //
    //     // Then
    //     MainWindow.WaitForStatus("1 customer found");
    // }
}
