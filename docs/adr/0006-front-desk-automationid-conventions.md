# AutomationId conventions, applied to the front desk app

**Context.** [Ticket 31](https://github.com/phassle/clicktest-framework/issues/31) decided the `AutomationId` rules for this repo's apps; the trivial app (ticket 41) was the first to apply them and to build the unit test that enforces them. [Ticket 46](https://github.com/phassle/clicktest-framework/issues/46) is the first ticket to apply those same rules to a second, real window, `FrontDeskForm`.

**Decision.** Kept ticket 31's rules as built: the `AutomationId` is the control's `Name` (WinForms gives no separate property); every window, every control a user acts on, and every control that shows data has one; ids are `<Purpose><ControlType>` in PascalCase English, static and unique within their window; rows in a list or grid are found by content, not by id; a fixed caption `Label` is exempt (`Tag = "caption"`). `AutomationIdRuleChecker` (ticket 41, `tests/FrontDesk.UnitTests/AutomationIdRuleChecker.cs`) is lifted into this ticket unchanged and applied to `FrontDeskForm`, per Spec 40's acceptance criterion: "A unit test creates each form and fails on an empty, default or duplicate control name."

**Front desk's ids.** `FrontDeskForm` (the window), `SearchTextBox`, `SearchButton`, `ResultsDataGridView`, `StatusLabel`. The one caption (`"Search for a member:"`) is exempt via `Tag = "caption"`, as the convention allows.

**Why a `DataGridView`, not a `ListView`, for the results.** Not itself an `AutomationId` decision, but it follows directly from "rows are found by content, not by id": FlaUI's UIA3 library exposes a WinForms `DataGridView` through the well-supported Grid/Table UI Automation pattern (`AsDataGridView()`, `Rows[i].Cells[j].Value`, confirmed directly against the FlaUI.Core 5.0.0 package while writing `FrontDeskWindow`), whereas a `ListView`'s per-column sub-item text is not reliably exposed to UI Automation at all. A page object that could not read a result row's member status by content would have to fall back to reading it by position or by a per-row id, which the convention rules out. `ResultsDataGridView`'s own `AutomationId` still follows the convention (`<Purpose><ControlType>`); only its rows are found by content.

**Considered options**

- **A new, front-desk-specific naming scheme**, in case the trivial app's single button-and-label window had not surfaced every case a richer form would need. Rejected: the rules already cover a text box, a button, a results control and a status label with no gap found, so there was nothing to add or change.
- **A `ListView` for the results**, matching the control type the trivial app's own existing `AutomationIdRuleChecker.CoveredTypes` list already named first. Rejected once FlaUI's grid pattern was confirmed working and the ListView sub-item limitation was found; see above.

**Consequences.** `AutomationIdRuleChecker`'s `CoveredTypes` list already included `DataGridView` (added when the checker was first written, for exactly this kind of future form), so no change to the checker itself was needed to cover the new control.
