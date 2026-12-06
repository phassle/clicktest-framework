using System.Net;
using System.Text;

namespace PrComment.Core;

/// <summary>What the evidence page says about the run it shows: the Spec and a one-line label (run id, Target, commit).</summary>
public sealed record EvidencePageInfo(int SpecNumber, string RunLabel);

/// <summary>
/// Renders the evidence page (issue #69): one self-contained HTML file with a
/// section per Scenario of the Spec, holding its Given/When/Then, its result
/// and the screenshot its Click test left. CI writes it into the Evidence
/// artifact on every pull request, so a reviewer can see that each Scenario
/// did what it says, not only that its test was green (found in #67: green
/// runs whose screenshots all showed a Windows setup screen).
///
/// Pure: the caller supplies each screenshot's image source (in CI a data
/// URI, so the page needs nothing beside it). Everything taken from the Spec
/// or the run is HTML-escaped, never markup.
/// </summary>
public static class EvidencePageRenderer
{
    /// <summary>The screenshot file a Scenario's Click test leaves (ClickTestBase: <c>&lt;method name&gt;.png</c>), or null when it has no single test.</summary>
    public static string? ScreenshotFileName(ScenarioMatch match) =>
        match.Kind is ScenarioResultKind.Passed or ScenarioResultKind.Failed && match.MatchedTestNames.Count == 1
            ? match.MatchedTestNames[0] + ".png"
            : null;

    public static string Render(EvidencePageInfo info, IReadOnlyList<ScenarioMatch> matches, Func<string, string?> screenshotSource)
    {
        var passed = matches.Count(m => m.Kind == ScenarioResultKind.Passed);
        var title = $"Acceptance Scenarios (BDD) for Spec #{info.SpecNumber}";

        var html = new StringBuilder();
        html.AppendLine("<!DOCTYPE html>");
        html.AppendLine("<html lang=\"en\"><head><meta charset=\"utf-8\">");
        html.AppendLine("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">");
        html.AppendLine($"<title>{Text(title)}</title>");
        html.AppendLine("<style>");
        html.AppendLine(Style);
        html.AppendLine("</style></head><body>");
        html.AppendLine("<header>");
        html.AppendLine($"<h1>{Text(title)}</h1>");
        html.AppendLine($"<p class=\"run\">{Text(info.RunLabel)}</p>");
        html.AppendLine($"<p class=\"sum\">{passed} of {matches.Count} Scenarios passed</p>");
        html.AppendLine("</header><main>");

        foreach (var match in matches)
        {
            html.AppendLine(RenderScenario(match, screenshotSource));
        }

        html.AppendLine("</main></body></html>");
        return html.ToString();
    }

    private static string RenderScenario(ScenarioMatch match, Func<string, string?> screenshotSource)
    {
        var scenario = match.Scenario;
        var (label, css) = match.Kind switch
        {
            ScenarioResultKind.Passed => ("Passed", "pass"),
            ScenarioResultKind.Failed => ("Failed", "fail"),
            ScenarioResultKind.NoTest => ("No test", "none"),
            ScenarioResultKind.Duplicate => ("Duplicate test: " + string.Join(", ", match.MatchedTestNames), "fail"),
            _ => ("?", "none"),
        };

        var section = new StringBuilder();
        section.AppendLine($"<section class=\"{css}\">");
        section.AppendLine("<div class=\"text\">");
        section.AppendLine($"<h2><span class=\"id\">{Text(scenario.Id)}</span> {Text(scenario.Name)}</h2>");
        section.AppendLine($"<p class=\"result\">{Text(label)}</p>");
        section.AppendLine("<ul class=\"steps\">");
        AppendSteps(section, "Given", scenario.Given);
        AppendSteps(section, "When", scenario.When);
        AppendSteps(section, "Then", scenario.Then);
        section.AppendLine("</ul></div>");

        var file = ScreenshotFileName(match);
        if (file is not null)
        {
            var source = screenshotSource(Path.GetFileNameWithoutExtension(file));
            section.AppendLine(source is null
                ? "<p class=\"shot missing\">No screenshot</p>"
                : $"<img src=\"{Attribute(source)}\" alt=\"Screenshot after {Attribute(scenario.Id)}\" loading=\"lazy\">");
        }

        section.AppendLine("</section>");
        return section.ToString();
    }

    private static void AppendSteps(StringBuilder section, string keyword, IReadOnlyList<string> steps)
    {
        for (var i = 0; i < steps.Count; i++)
        {
            section.AppendLine($"<li><b>{(i == 0 ? keyword : "And")}</b> {Text(steps[i])}</li>");
        }
    }

    private static string Text(string value) => WebUtility.HtmlEncode(value);

    private static string Attribute(string value) => WebUtility.HtmlEncode(value);

    private const string Style = """
        :root{color-scheme:light dark;--bg:light-dark(#fff,#16181b);--ink:light-dark(#16181b,#eceef1);--soft:light-dark(#5c6470,#a5adb8);--rule:light-dark(#dde1e6,#2e333a);--pass:light-dark(#0a7a3d,#4cc883);--fail:light-dark(#b3261e,#f28b82)}
        *{box-sizing:border-box;min-width:0}
        body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
        header,main{max-width:1240px;margin:0 auto;padding:24px max(4vw,16px)}
        h1{font-size:clamp(28px,4vw,40px);line-height:1.1;margin:0 0 6px}
        .run{color:var(--soft);margin:0;overflow-wrap:anywhere}
        .sum{font-size:20px;font-weight:700;margin:12px 0 0}
        section{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,7fr);gap:24px;padding:24px 0;border-top:1px solid var(--rule)}
        h2{font-size:20px;margin:0 0 4px}
        .id{color:var(--soft)}
        .result{font-weight:700;margin:0 0 10px}
        .pass .result{color:var(--pass)}
        .fail .result{color:var(--fail)}
        .steps{list-style:none;margin:0;padding:0}
        .steps li{margin-bottom:4px}
        img{width:100%;height:auto;border:1px solid var(--rule)}
        .missing{color:var(--soft)}
        @media(max-width:760px){section{grid-template-columns:minmax(0,1fr)}}
        """;
}
