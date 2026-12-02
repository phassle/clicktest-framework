using FrontDesk.Core;

namespace FrontDesk;

/// <summary>
/// The front desk app's main window (Spec 40; replaces the trivial app's
/// MainForm). Built only for search (AC1, ticket 46) -- the controls below
/// are every control AC1 needs, no more. Subscription status (AC2, #49) and
/// check-in (AC3, #52) are not built here; <see cref="Clock"/> is exposed so
/// those tickets do not need to replumb the constructor to get it.
/// AutomationId values follow ticket 31's convention
/// (&lt;Purpose&gt;&lt;ControlType&gt;, PascalCase, unique within the
/// window); in WinForms the AutomationId is the control's Name. The results
/// grid is a DataGridView rather than a ListView: FlaUI's UIA3 library
/// (ticket 25) exposes it through the well-supported Grid/Table UI
/// Automation pattern (<c>AsDataGridView()</c>, <c>Rows[i].Cells[j].Value</c>
/// -- confirmed directly against the FlaUI.Core 5.0.0 package while writing
/// the Click tests), where a WinForms ListView's per-column sub-item text is
/// not reliably exposed to UI Automation at all.
/// </summary>
public sealed class FrontDeskForm : Form
{
    private readonly MemberRepository _repository;

    /// <summary>Exposed for a later ticket's subscription-status/check-in logic (Spec 40: "all date logic goes through one clock").</summary>
    public IClock Clock { get; }

    public TextBox SearchTextBox { get; }
    public Button SearchButton { get; }
    public DataGridView ResultsDataGridView { get; }
    public Label StatusLabel { get; }

    public FrontDeskForm(MemberRepository repository, IClock clock)
    {
        _repository = repository;
        Clock = clock;

        Name = "FrontDeskForm";
        Text = "Front Desk";
        ClientSize = new Size(560, 360);

        var searchCaptionLabel = new Label
        {
            Text = "Search for a member:",
            Location = new Point(20, 23),
            AutoSize = true,
            Tag = "caption", // exempt from the AutomationId rule: a fixed caption, not data a user reads.
        };

        SearchTextBox = new TextBox
        {
            Name = "SearchTextBox",
            Location = new Point(170, 20),
            Width = 250,
        };
        SearchTextBox.KeyDown += (_, e) =>
        {
            if (e.KeyCode == Keys.Enter)
            {
                e.SuppressKeyPress = true;
                PerformSearch();
            }
        };

        SearchButton = new Button
        {
            Name = "SearchButton",
            Text = "Search",
            Location = new Point(430, 18),
            AutoSize = true,
        };
        SearchButton.Click += (_, _) => PerformSearch();

        ResultsDataGridView = new DataGridView
        {
            Name = "ResultsDataGridView",
            Location = new Point(20, 60),
            Size = new Size(520, 250),
            AllowUserToAddRows = false,
            AllowUserToDeleteRows = false,
            AllowUserToResizeRows = false,
            ReadOnly = true,
            AutoGenerateColumns = false,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect,
            RowHeadersVisible = false,
        };
        ResultsDataGridView.Columns.Add("Name", "Name");
        ResultsDataGridView.Columns.Add("MemberStatus", "Member status");

        StatusLabel = new Label
        {
            Name = "StatusLabel",
            Text = string.Empty,
            Location = new Point(20, 320),
            AutoSize = true,
        };

        Controls.Add(searchCaptionLabel);
        Controls.Add(SearchTextBox);
        Controls.Add(SearchButton);
        Controls.Add(ResultsDataGridView);
        Controls.Add(StatusLabel);
    }

    /// <summary>
    /// AC1: runs the search behind the form (MemberSearch.Search) and shows
    /// its outcome -- the list of matches, "Enter a name to search" or "No
    /// members found".
    /// </summary>
    private void PerformSearch()
    {
        var allMembers = _repository.GetAllMembers();
        var result = MemberSearch.Search(allMembers, SearchTextBox.Text);

        ResultsDataGridView.Rows.Clear();

        switch (result.Kind)
        {
            case SearchResultKind.EmptyQuery:
                StatusLabel.Text = "Enter a name to search";
                break;
            case SearchResultKind.NoMatches:
                StatusLabel.Text = "No members found";
                break;
            case SearchResultKind.Matches:
                StatusLabel.Text = string.Empty;
                foreach (var member in result.Members)
                {
                    ResultsDataGridView.Rows.Add(member.Name, member.Status.ToString());
                }
                break;
        }
    }
}
