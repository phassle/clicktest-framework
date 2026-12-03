namespace PrComment.Core;

/// <summary>
/// One requirement from a Spec's Gherkin, as GLOSSARY.md defines it: "One
/// requirement written as Given/When/Then, with an id such as AS-1 that is
/// stable within its Spec." Each step list holds step text only, in order,
/// with its Gherkin keyword (Given/When/Then/And) stripped -- the keyword is
/// reconstructed for display by <see cref="CommentRenderer"/>.
/// </summary>
public sealed record Scenario(
    string Id,
    string Name,
    IReadOnlyList<string> Given,
    IReadOnlyList<string> When,
    IReadOnlyList<string> Then);
