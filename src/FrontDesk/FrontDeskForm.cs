using FrontDesk.Core;

namespace FrontDesk;

/// <summary>
/// The front desk app's main window (Spec 40; replaces the trivial app's
/// MainForm). Search (AC1, ticket 46), subscription status (AC2, ticket 49)
/// and check-in (AC3, ticket 52) are all built here; the form stays thin
/// (Spec 40, "Testing Decisions": "The forms stay thin so that this seam
/// covers the logic") -- every decision and every database read/write goes
/// through <see cref="MemberRepository"/>, <see cref="SubscriptionStatusResolver"/>
/// and <see cref="CheckInService"/>, all built with TDD
/// (tests/FrontDesk.Core.Tests). AutomationId values follow ticket 31's convention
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
    private readonly CheckInService _checkInService;

    /// <summary>Exposed for Spec 40: "all date logic goes through one clock".</summary>
    public IClock Clock { get; }

    /// <summary>The members currently shown in <see cref="ResultsDataGridView"/>, in row order (AC2: looks up the selected row's member by position, since a row carries no id of its own -- ticket 31's "rows are found by content, not by id").</summary>
    private IReadOnlyList<Member> _lastResults = Array.Empty<Member>();

    public TextBox SearchTextBox { get; }
    public Button SearchButton { get; }
    public DataGridView ResultsDataGridView { get; }
    public Label StatusLabel { get; }
    public Label SubscriptionStatusLabel { get; }
    public Label LastCheckInLabel { get; }
    public Button CheckInButton { get; }
    public Label CheckInStatusLabel { get; }

    public FrontDeskForm(MemberRepository repository, IClock clock)
    {
        _repository = repository;
        Clock = clock;
        _checkInService = new CheckInService(repository, clock);

        Name = "FrontDeskForm";
        Text = "Front Desk";
        ClientSize = new Size(560, 480);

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

        var lastCheckInCaptionLabel = new Label
        {
            Text = "Last check-in:",
            Location = new Point(20, 380),
            AutoSize = true,
            Tag = "caption", // exempt from the AutomationId rule: a fixed caption, not data a user reads.
        };

        LastCheckInLabel = new Label
        {
            Name = "LastCheckInLabel",
            Text = string.Empty,
            Location = new Point(170, 380),
            AutoSize = true,
        };

        CheckInButton = new Button
        {
            Name = "CheckInButton",
            Text = "Check in",
            Location = new Point(20, 415),
            AutoSize = true,
        };
        CheckInButton.Click += (_, _) => PerformCheckIn();

        CheckInStatusLabel = new Label
        {
            Name = "CheckInStatusLabel",
            Text = string.Empty,
            Location = new Point(170, 420),
            AutoSize = true,
        };

        Controls.Add(searchCaptionLabel);
        Controls.Add(SearchTextBox);
        Controls.Add(SearchButton);
        Controls.Add(ResultsDataGridView);
        Controls.Add(StatusLabel);
        Controls.Add(subscriptionStatusCaptionLabel);
        Controls.Add(SubscriptionStatusLabel);
        Controls.Add(lastCheckInCaptionLabel);
        Controls.Add(LastCheckInLabel);
        Controls.Add(CheckInButton);
        Controls.Add(CheckInStatusLabel);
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

    /// <summary>The member the results grid currently has selected, or null when nothing is (AC2/AC3: looked up by row position, ticket 31: "rows are found by content, not by id").</summary>
    private Member? SelectedMember
    {
        get
        {
            var selectedRowIndex = ResultsDataGridView.CurrentRow?.Index ?? -1;
            return selectedRowIndex < 0 || selectedRowIndex >= _lastResults.Count
                ? null
                : _lastResults[selectedRowIndex];
        }
    }

    /// <summary>
    /// AC2: "For the selected member the app shows exactly one subscription
    /// status." Runs whenever the grid's selection changes -- including to
    /// nothing, which clears every per-member label. Also shows the
    /// selected member's last granted check-in day (AC3's Scenario: "the
    /// last check-in for ... shows ...") and clears any check-in result
    /// message left over from a previous selection.
    /// </summary>
    private void ShowSubscriptionStatusForSelection()
    {
        CheckInStatusLabel.Text = string.Empty;

        var member = SelectedMember;
        if (member is null)
        {
            SubscriptionStatusLabel.Text = string.Empty;
            LastCheckInLabel.Text = string.Empty;
            return;
        }

        var subscriptions = _repository.GetSubscriptionsForMember(member.Id);
        var freezes = _repository.GetFreezesForSubscriptions(subscriptions.Select(s => s.Id).ToArray());
        var status = SubscriptionStatusResolver.Resolve(subscriptions, freezes, Clock.Today);

        SubscriptionStatusLabel.Text = status.DisplayText;
        ShowLastCheckIn(member);
    }

    /// <summary>
    /// AC3: "the staff member checks the member in". Denied and
    /// already-checked-in-today both leave the selection as it is; a
    /// granted check-in also refreshes <see cref="LastCheckInLabel"/> to
    /// today, since <see cref="CheckInService.CheckIn"/> just recorded it.
    /// Does nothing when no member is selected.
    /// </summary>
    private void PerformCheckIn()
    {
        var member = SelectedMember;
        if (member is null)
        {
            return;
        }

        var outcome = _checkInService.CheckIn(member);

        CheckInStatusLabel.Text = outcome.DisplayText;
        ShowLastCheckIn(member);
    }

    private void ShowLastCheckIn(Member member)
    {
        var lastCheckIn = _repository.GetLastGrantedCheckInDay(member.Id);
        LastCheckInLabel.Text = lastCheckIn is { } day ? day.ToString("yyyy-MM-dd") : string.Empty;
    }
}
