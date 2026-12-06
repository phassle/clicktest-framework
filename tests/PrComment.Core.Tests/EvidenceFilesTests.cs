using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="EvidenceFiles.FindScreenshot"/>, which picks a Click
/// test's screenshot out of every file path in a run's Evidence folder.
/// Found live on PR #70: in `local` mode (the Outer loop) the screenshots
/// only exist inside the test framework's attachment folders, several levels
/// down; in `ssh://` mode they are also copied to the top of the folder.
/// </summary>
[TestFixture]
public class EvidenceFilesTests
{
    [Test]
    public void A_screenshot_at_the_top_of_the_folder_is_found()
    {
        var files = new[] { "/e/run/AS_1_Search_for_a_member.png", "/e/run/test-results.trx" };

        Assert.That(EvidenceFiles.FindScreenshot(files, "AS_1_Search_for_a_member"),
            Is.EqualTo("/e/run/AS_1_Search_for_a_member.png"));
    }

    [Test]
    public void A_screenshot_only_in_a_nested_attachment_folder_is_found()
    {
        var files = new[] { "/e/run/runneradmin_x/In/guid/host/AS_1_Search_for_a_member.png" };

        Assert.That(EvidenceFiles.FindScreenshot(files, "AS_1_Search_for_a_member"),
            Is.EqualTo("/e/run/runneradmin_x/In/guid/host/AS_1_Search_for_a_member.png"));
    }

    [Test]
    public void The_shallowest_copy_wins_when_there_are_several()
    {
        var files = new[]
        {
            "/e/run/agent_x/In/guid/host/AS_1_Search_for_a_member.png",
            "/e/run/AS_1_Search_for_a_member.png",
        };

        Assert.That(EvidenceFiles.FindScreenshot(files, "AS_1_Search_for_a_member"),
            Is.EqualTo("/e/run/AS_1_Search_for_a_member.png"));
    }

    [Test]
    public void Another_test_whose_name_starts_the_same_is_not_taken()
    {
        var files = new[] { "/e/run/AS_10_A_member_with_a_frozen_subscription_is_denied.png" };

        Assert.That(EvidenceFiles.FindScreenshot(files, "AS_1"), Is.Null);
    }

    [Test]
    public void No_screenshot_gives_null()
    {
        Assert.That(EvidenceFiles.FindScreenshot(Array.Empty<string>(), "AS_1_Search_for_a_member"), Is.Null);
    }
}
