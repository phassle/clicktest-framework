namespace PrComment.Core;

/// <summary>One Scenario's row: the Scenario itself, its result, and the Click test method name(s) that produced it (empty for <see cref="ScenarioResultKind.NoTest"/>, one for a single match, two or more for a <see cref="ScenarioResultKind.Duplicate"/>).</summary>
public sealed record ScenarioMatch(Scenario Scenario, ScenarioResultKind Kind, IReadOnlyList<string> MatchedTestNames);
