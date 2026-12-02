using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Tools;

namespace TrivialApp.ClickTests.Shared;

/// <summary>
/// The one shared helper every Click test waits through (ticket 30's flaky
/// click test policy). No Click test calls Thread.Sleep: every wait is a
/// condition polled on a fixed interval, with one named constant per limit.
/// A failed wait names what it waited for and the limit it hit.
/// </summary>
public static class ClickTestWait
{
    /// <summary>An element to appear, or a value to change: 5 seconds, polled every 100 ms.</summary>
    public static readonly TimeSpan ElementTimeout = TimeSpan.FromSeconds(5);

    public static readonly TimeSpan PollingInterval = TimeSpan.FromMilliseconds(100);

    /// <summary>The app's main window after start: 30 seconds.</summary>
    public static readonly TimeSpan MainWindowTimeout = TimeSpan.FromSeconds(30);

    /// <summary>One Click test, start to finish: 2 minutes.</summary>
    public static readonly TimeSpan TestTimeout = TimeSpan.FromMinutes(2);

    public static Window ForMainWindow(Application app, AutomationBase automation, TimeSpan? timeout = null)
    {
        var limit = timeout ?? MainWindowTimeout;
        var result = Retry.WhileNull(
            () => app.GetMainWindow(automation),
            timeout: limit,
            interval: PollingInterval,
            ignoreException: true);

        if (!result.Success || result.Result is null)
        {
            throw new TimeoutException($"The app's main window did not appear within {limit.TotalSeconds:0}s.");
        }

        return result.Result;
    }

    /// <summary>Waits for an element found by its AutomationId. Throws, naming the id and the limit, if it never appears.</summary>
    public static T ForElement<T>(Func<T?> find, string automationId, TimeSpan? timeout = null)
        where T : AutomationElement
    {
        var limit = timeout ?? ElementTimeout;
        var result = Retry.WhileNull(find, timeout: limit, interval: PollingInterval, ignoreException: true);

        if (!result.Success || result.Result is null)
        {
            throw new TimeoutException($"No element with AutomationId '{automationId}' appeared within {limit.TotalSeconds:0}s.");
        }

        return result.Result;
    }

    /// <summary>Waits for an arbitrary condition, such as a label's text changing. Throws, naming what it waited for, on timeout.</summary>
    public static void ForCondition(Func<bool> condition, string description, TimeSpan? timeout = null)
    {
        var limit = timeout ?? ElementTimeout;
        var result = Retry.WhileFalse(condition, timeout: limit, interval: PollingInterval, ignoreException: true);

        if (!result.Success)
        {
            throw new TimeoutException($"Condition '{description}' was not met within {limit.TotalSeconds:0}s.");
        }
    }
}
