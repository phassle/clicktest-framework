using FrontDesk.Core;

namespace FrontDesk;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        AppOptions options;
        try
        {
            options = AppOptions.Parse(args);
        }
        catch (ArgumentException ex)
        {
            Console.Error.WriteLine(ex.Message);
            Console.Error.WriteLine("Usage: FrontDesk --database <path> [--today <YYYY-MM-DD>]");
            return 1;
        }

        ApplicationConfiguration.Initialize();
        Application.Run(new FrontDeskForm(new MemberRepository(options.DatabasePath), options.Clock));
        return 0;
    }
}
