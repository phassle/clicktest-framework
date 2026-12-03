using System.Globalization;

namespace FrontDesk.Core;

/// <summary>
/// Parses the app's command line: "--database &lt;path&gt; and --today
/// &lt;YYYY-MM-DD&gt;" (Spec 40, "The front desk app"). --today is optional;
/// without it, the clock is the real one.
/// </summary>
public sealed record AppOptions(string DatabasePath, IClock Clock)
{
    public static AppOptions Parse(string[] args)
    {
        string? databasePath = null;
        DateOnly? today = null;

        var index = 0;
        while (index < args.Length)
        {
            var flag = args[index];
            switch (flag)
            {
                case "--database":
                    databasePath = RequireValue(args, ref index, flag);
                    break;
                case "--today":
                    var rawToday = RequireValue(args, ref index, flag);
                    if (!DateOnly.TryParseExact(rawToday, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsed))
                    {
                        throw new ArgumentException($"--today must be a date in the form YYYY-MM-DD; got '{rawToday}'.");
                    }
                    today = parsed;
                    break;
                default:
                    throw new ArgumentException($"Unknown argument: {flag}");
            }
        }

        if (databasePath is null)
        {
            throw new ArgumentException("--database <path> is required.");
        }

        IClock clock = today is { } fixedToday ? new FixedClock(fixedToday) : new SystemClock();
        return new AppOptions(databasePath, clock);
    }

    private static string RequireValue(string[] args, ref int index, string flag)
    {
        if (index + 1 >= args.Length)
        {
            throw new ArgumentException($"{flag} needs a value.");
        }

        var value = args[index + 1];
        index += 2;
        return value;
    }
}
