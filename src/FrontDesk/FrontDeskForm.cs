using FrontDesk.Core;

namespace FrontDesk;

/// <summary>
/// The front desk app's main window (Spec 40; replaces the trivial app's
/// MainForm). Search (AC1, ticket 46) and subscription status (AC2,
/// ticket 49) are built; check-in (AC3, #52) is not, <see cref="Clock"/> is
/// exposed so that ticket does not need to replumb the constructor to get
/// it. AutomationId values follow ticket 31's convention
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

    /// <summary>Exposed for a later ticket's check-in logic (Spec 40: "all date logic goes through one clock").</summary>
    public IClock Clock { get; }

    /// <summary>The members currently shown in <see cref="ResultsDataGridView"/>, in row order (AC2: looks up the selected row's member by position, since a row carries no id of its own -- ticket 31's "rows are found by content, not by id").</summary>
    private IReadOnlyList<Member> _lastResults = Array.Empty<Member>();

    public TextBox SearchTextBox { get; }
    public Button SearchButton { get; }
    public DataGridView ResultsDataGridView { get; }
    public Label StatusLabel { get; }
    public Label SubscriptionStatusLabel { get; }

    public FrontDeskForm(MemberRepository repository, IClock clock)
    {
        _repository = repository;
        Clock = clock;

        Name = "FrontDeskForm";
        Text = "Front Desk";
        ClientSize = new Size(560, 420);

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

        // CurrentCellChanged, not SelectionChanged: confirmed live against
        // the real Target while building this ticket. SelectionChanged
        // tracks the grid's Selected rows/cells, not CurrentRow -- so after
        // PerformSearch's own ClearSelection() (which deselects but leaves
        // CurrentCell untouched) the handler still read the old CurrentRow
        // and showed its status, and the later `CurrentCell = null` raised
        // no SelectionChanged at all (no Selected state changed by it).
        // CurrentCellChanged fires exactly when CurrentRow itself changes,
        // including to null, which is what this label needs to track.
        ResultsDataGridView.CurrentCellChanged += (_, _) => ShowSubscriptionStatusForSelection();

        StatusLabel = new Label
        {
            Name = "StatusLabel",
            Text = string.Empty,
            Location = new Point(20, 320),
            AutoSize = true,
        };

        var subscriptionStatusCaptionLabel = new Label
        {
            Text = "Subscription status:",
            Location = new Point(20, 350),
            AutoSize = true,
            Tag = "caption", // exempt from the AutomationId rule: a fixed caption, not data a user reads.
        };

        SubscriptionStatusLabel = new Label
        {
            Name = "SubscriptionStatusLabel",
            Text = string.Empty,
            Location = new Point(170, 350),
            AutoSize = true,
        };

        Controls.Add(searchCaptionLabel);
        Controls.Add(SearchTextBox);
        Controls.Add(SearchButton);
        Controls.Add(ResultsDataGridView);
        Controls.Add(StatusLabel);
        Controls.Add(subscriptionStatusCaptionLabel);
        Controls.Add(SubscriptionStatusLabel);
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
        _lastResults = result.Members;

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

        // A new search starts with nothing selected: "selects" (AC2) is a
        // deliberate, later action, not a side effect of searching. WinForms
        // otherwise gives a freshly populated DataGridView a current cell on
        // its own, which would fire SelectionChanged below as if the first
        // row had been selected.
        ResultsDataGridView.ClearSelection();
        ResultsDataGridView.CurrentCell = null;
    }

    /// <summary>
    /// AC2: "For the selected member the app shows exactly one subscription
    /// status." Runs whenever the grid's selection changes -- including to
    /// nothing, which clears the label (ticket 31: rows are found by
    /// content, so the selected member comes from <see cref="_lastResults"/>
    /// by row position, not from any id the grid itself carries).
    /// </summary>
    private void ShowSubscriptionStatusForSelection()
    {
        var selectedRowIndex = ResultsDataGridView.CurrentRow?.Index ?? -1;
        if (selectedRowIndex < 0 || selectedRowIndex >= _lastResults.Count)
        {
            SubscriptionStatusLabel.Text = string.Empty;
            return;
        }

        var member = _lastResults[selectedRowIndex];
        var subscriptions = _repository.GetSubscriptionsForMember(member.Id);
        var freezes = _repository.GetFreezesForSubscriptions(subscriptions.Select(s => s.Id).ToArray());
        var status = SubscriptionStatusResolver.Resolve(subscriptions, freezes, Clock.Today);

        SubscriptionStatusLabel.Text = status.DisplayText;
    }
}
