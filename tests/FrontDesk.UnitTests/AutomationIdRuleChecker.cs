using System.Text.RegularExpressions;

namespace FrontDesk.UnitTests;

/// <summary>
/// Enforces Spec 40's AutomationId rules (ticket 31). In WinForms the
/// AutomationId is the control's Name, so this walks a form's control tree
/// and reports a violation for every window or covered control whose Name is
/// empty, a designer default (such as "button1"), or shared with another
/// control in the same window.
/// </summary>
/// <remarks>
/// A Label that is a fixed caption, not data a user reads, is exempt: set its
/// Tag to the literal string "caption" to opt it out.
/// This checker has no WinForms-specific dependency beyond <see cref="Form"/>
/// and <see cref="Control"/>. Ticket 41 wrote it for the trivial app's
/// MainForm; ticket 46 lifted it, unchanged, into this project
/// (FrontDesk.UnitTests) when the front desk app's FrontDeskForm became its
/// second caller.
/// </remarks>
public static class AutomationIdRuleChecker
{
    private static readonly Type[] CoveredTypes =
    {
        typeof(Button),
        typeof(TextBoxBase),
        typeof(CheckBox),
        typeof(ListControl),
        typeof(ListView),
        typeof(DataGridView),
        typeof(TabControl),
        typeof(Label),
    };

    public static IReadOnlyList<string> FindViolations(Form form)
    {
        ArgumentNullException.ThrowIfNull(form);

        var violations = new List<string>();
        var seenNames = new Dictionary<string, Control>(StringComparer.Ordinal);

        // A window's own name is expected to equal its purpose-named class
        // (ticket 31's own example is "FrontDeskForm"), so only emptiness is
        // a violation here: the typeName-plus-digits heuristic below is for
        // generic controls such as "button1", not for a window named after
        // itself.
        if (string.IsNullOrWhiteSpace(form.Name))
        {
            violations.Add($"Window '{form.GetType().Name}' has no AutomationId (Name is empty).");
        }
        else
        {
            seenNames[form.Name] = form;
        }

        foreach (var control in Walk(form))
        {
            if (!IsCovered(control) || IsExemptCaption(control))
            {
                continue;
            }

            if (IsEmptyOrDefault(control.Name, control.GetType()))
            {
                violations.Add($"Control '{Describe(control)}' has no AutomationId (Name is empty or a designer default).");
                continue;
            }

            if (seenNames.TryGetValue(control.Name, out var other))
            {
                violations.Add($"Control '{Describe(control)}' shares its AutomationId '{control.Name}' with '{Describe(other)}'.");
            }
            else
            {
                seenNames[control.Name] = control;
            }
        }

        return violations;
    }

    private static IEnumerable<Control> Walk(Control root)
    {
        foreach (Control child in root.Controls)
        {
            yield return child;

            foreach (var grandchild in Walk(child))
            {
                yield return grandchild;
            }
        }
    }

    private static bool IsExemptCaption(Control control) =>
        control is Label && Equals(control.Tag, "caption");

    private static bool IsCovered(Control control) =>
        CoveredTypes.Any(coveredType => coveredType.IsInstanceOfType(control));

    private static bool IsEmptyOrDefault(string name, Type controlType)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            return true;
        }

        // WinForms designer defaults are the camelCase type name plus a
        // number, e.g. "button1", "label2".
        var defaultPrefix = char.ToLowerInvariant(controlType.Name[0]) + controlType.Name[1..];
        return Regex.IsMatch(name, $"^{Regex.Escape(defaultPrefix)}\\d*$", RegexOptions.IgnoreCase);
    }

    private static string Describe(Control control) =>
        string.IsNullOrEmpty(control.Name) ? $"<unnamed {control.GetType().Name}>" : control.Name;
}
