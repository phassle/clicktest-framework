using NUnit.Framework;
using TrivialApp.ClickTests.Shared;

namespace TrivialApp.ClickTests;

/// <summary>
/// Ticket 41: one Click test, green on the hosted runner. Proves the inner
/// and outer loop before the front desk app replaces this trivial app.
/// </summary>
[TestFixture]
[Category("TrivialApp")]
public class TrivialAppClickTests : ClickTestBase
{
    [Test]
    [CancelAfter(120_000)] // One Click test, start to finish: 2 minutes (ticket 30).
    public void Click_ChangesLabel()
    {
        // Given
        Assert.That(MainWindow.ResultText, Is.EqualTo("Not clicked"));

        // When
        MainWindow.ClickTheButton();

        // Then
        MainWindow.WaitForResultText("Clicked");
        Assert.That(MainWindow.ResultText, Is.EqualTo("Clicked"));
    }
}
