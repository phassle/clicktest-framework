# Scenarios for TimeXtender Data Integration (TDI), before sign-in.
# Experiment: does the same flow work on a real app that is not ours?
# See learnings/2026-12-06-tdi-build-on-the-target.md.
#
# Each Scenario was checked by hand against the running app on the Target
# (2026-12-06, UI Automation over the Desktop session). None clicks "Sign in":
# that opens a browser to the identity provider, which needs a test account.
#
# Finding elements: the app has no stable AutomationIds (every id is a window
# handle), so a Click test finds them by visible text:
#   main window   Window "Timextender Data Integration"
#   dialog        Window "Get Started", heading Text "Sign In"
#   email box     the element after Text "Email:" (class WindowsForms10.EDIT...)
#   sign-in       Pane "Sign in" (class WindowsForms10.BUTTON...)
#   next          Pane "< Next" (its UI Automation name; the screen shows "Next >")

Feature: Signing in to TDI
  Before anything else, TDI asks the user to sign in with their email.

  @tdi @sign-in @happy
  Scenario: AS-1 The app asks the user to sign in when it starts
    Given TDI is started with no signed-in user
    Then the "Get Started" dialog shows "Sign In"
    And the dialog says "Sign in to use the product. A browser window opens to complete sign-in with the configured provider."
    And the main window cannot be used

  @tdi @sign-in @error
  Scenario: AS-2 Sign in waits for an email
    Given TDI shows the "Sign In" dialog
    When the email field is empty
    Then "Sign in" cannot be clicked
    And "Next" cannot be clicked

  @tdi @sign-in @happy
  Scenario: AS-3 Typing an email lets the user sign in
    Given TDI shows the "Sign In" dialog
    When the user types "test@example.com" in the email field
    Then "Sign in" can be clicked

  @tdi @sign-in @negative
  Scenario: AS-4 Clearing the email stops the user from signing in
    Given TDI shows the "Sign In" dialog
    And the user has typed "test@example.com" in the email field
    When the user clears the email field
    Then "Sign in" cannot be clicked

  # Waiting for a test account (asked for on 2026-12-06):
  # - signing in with the test account closes the dialog and enables the main window
  # - Scenarios on the main window (open a project, the Solution Explorer)
