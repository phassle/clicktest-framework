using NUnit.Framework;
using PrComment.Core;

namespace PrComment.Core.Tests;

/// <summary>
/// Seam: <see cref="PullRequestComments.FindIdContaining"/>, which reads the
/// output of <c>gh api --paginate --slurp .../issues/{n}/comments</c> (an
/// array holding one array of comments per page) and picks the report
/// comment's id.
/// </summary>
[TestFixture]
public class PullRequestCommentsTests
{
    private const string Marker = "<!-- clicktest-scenario-report:";

    [Test]
    public void The_marker_comment_on_the_first_page_is_found()
    {
        const string pages = """
            [[{"id":1,"body":"looks good"},{"id":2,"body":"<!-- clicktest-scenario-report:40 -->\nreport"}]]
            """;

        Assert.That(PullRequestComments.FindIdContaining(pages, Marker), Is.EqualTo(2));
    }

    [Test]
    public void The_marker_comment_on_a_later_page_is_found()
    {
        const string pages = """
            [
              [{"id":1,"body":"first"},{"id":2,"body":"second"}],
              [{"id":3,"body":"third"},{"id":7362697000,"body":"<!-- clicktest-scenario-report:40 -->"}]
            ]
            """;

        Assert.That(PullRequestComments.FindIdContaining(pages, Marker), Is.EqualTo(7362697000L));
    }

    [Test]
    public void No_comment_with_the_marker_gives_null()
    {
        const string pages = """
            [[{"id":1,"body":"first"}],[{"id":2,"body":"second"}]]
            """;

        Assert.That(PullRequestComments.FindIdContaining(pages, Marker), Is.Null);
    }

    [Test]
    public void A_pull_request_with_no_comments_gives_null()
    {
        Assert.That(PullRequestComments.FindIdContaining("[[]]", Marker), Is.Null);
    }

    [Test]
    public void The_oldest_marker_comment_wins_when_there_are_two()
    {
        const string pages = """
            [[{"id":5,"body":"<!-- clicktest-scenario-report:40 --> old"}],[{"id":9,"body":"<!-- clicktest-scenario-report:40 --> new"}]]
            """;

        Assert.That(PullRequestComments.FindIdContaining(pages, Marker), Is.EqualTo(5));
    }

    [Test]
    public void A_comment_with_a_null_body_is_skipped()
    {
        const string pages = """
            [[{"id":1,"body":null},{"id":2,"body":"<!-- clicktest-scenario-report:40 -->"}]]
            """;

        Assert.That(PullRequestComments.FindIdContaining(pages, Marker), Is.EqualTo(2));
    }
}
