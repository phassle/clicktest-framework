namespace PrComment.Core;

/// <summary>What a Scenario's row in the PR comment shows (ticket 47, AC1-AC6).</summary>
public enum ScenarioResultKind
{
    /// <summary>Exactly one test matched, and it passed.</summary>
    Passed,

    /// <summary>Exactly one test matched, and it failed.</summary>
    Failed,

    /// <summary>No test in the Spec's category matched this Scenario's id prefix.</summary>
    NoTest,

    /// <summary>More than one test in the Spec's category matched this Scenario's id prefix. Fails the check (ticket 29).</summary>
    Duplicate,
}
