using FrontDesk.ClickTests.Shared;
using NUnit.Framework;

namespace Tdi.ClickTests;

/// <summary>
/// One Click test per Scenario of Spec #77, TDI's Sign In dialog. The
/// category binds them to the Spec and the method name's prefix to the
/// Scenario (ticket 29), so the evidence page can show each Scenario with
/// its screenshot.
/// </summary>
[TestFixture]
[Category("Spec-77")]
[CancelAfter(120_000)]
public class SignInClickTests : TdiClickTestBase
{
    private const string Email = "test@example.com";

    [Test]
    public void AS_1_The_app_asks_the_user_to_sign_in_when_it_starts()
    {
        Assert.That(SignIn.ShowsText("Sign In"), Is.True, "the dialog's heading \"Sign In\"");
        Assert.That(
            SignIn.ShowsText("Sign in to use the product. A browser window opens to complete sign-in with the configured provider."),
            Is.True,
            "the dialog's explanation");
        Assert.That(MainWindow.IsEnabled, Is.False, "the main window cannot be used while the dialog is open");
    }

    [Test]
    public void AS_2_Sign_in_waits_for_an_email()
    {
        Assert.That(SignIn.SignInCanBeClicked, Is.False, "\"Sign in\" with an empty email");
        Assert.That(SignIn.NextCanBeClicked, Is.False, "\"Next\" with an empty email");
    }

    [Test]
    public void AS_3_Typing_an_email_lets_the_user_sign_in()
    {
        SignIn.TypeEmail(Email);

        ClickTestWait.ForCondition(() => SignIn.SignInCanBeClicked, "\"Sign in\" can be clicked");
    }

    [Test]
    public void AS_4_Clearing_the_email_stops_the_user_from_signing_in()
    {
        SignIn.TypeEmail(Email);
        ClickTestWait.ForCondition(() => SignIn.SignInCanBeClicked, "\"Sign in\" can be clicked after typing");

        SignIn.ClearEmail();

        ClickTestWait.ForCondition(() => !SignIn.SignInCanBeClicked, "\"Sign in\" cannot be clicked after clearing");
    }
}
