# clicktest-framework

How AI coding agents run tests against Windows .exe apps, from a Mac or a PC and in CI.

## Language

### Tests

**Click test**:
A test that drives the app's real UI and checks what the app shows. Each click test implements exactly one **Scenario**. It is a separate layer from the unit tests written in TDD.
_Avoid_: Functional test, UI test, e2e test

**Scenario**:
One requirement written as Given/When/Then, with an id such as `AS-1` that is stable within its **Spec**.
_Avoid_: Acceptance test, test case

**Spec**:
The issue that holds a feature's requirements, including its **Scenarios**.
_Avoid_: PRD, requirements document

**Evidence**:
What a run leaves behind to show why a **Click test** passed or failed, such as a screenshot of the app.
_Avoid_: Artifacts, logs

### Front desk

**Member status**:
Whether a person may use the gym at all: Active, Blocked or Former.
_Avoid_: Status (alone)

**Subscription status**:
What a member's subscription allows today: Active, Frozen, Cancelling or No active subscription.
_Avoid_: Membership status, plan status

**Check-in**:
Recording at the front desk that a member arrives. It is granted or denied.
_Avoid_: Visit, entry, access event

### Loops

**Inner loop**:
The build-and-test cycle a coding agent runs while it develops, against a **Target**.

**Outer loop**:
The same **Click tests** run automatically on every pull request, as a gate before merge.
_Avoid_: CI loop, pipeline

### Running

**Target**:
The Windows machine a run executes on, known to the tests only by its address.
_Avoid_: Run environment, test machine, VM

**Desktop session**:
The logged-in Windows session on a **Target** that can show windows. A **Click test** can only drive an app that runs in it.
_Avoid_: Interactive session, console session, logged-in session

**Run command**:
The single command that builds the app on a **Target**, runs the **Click tests** there and brings back the result and the **Evidence**.
_Avoid_: Runner, runner command

**Readiness check**:
A read-only check that reports whether a **Target** can run **Click tests**: its **Desktop session** is active, the screen is at least 1024x768, .NET and git are installed, and no Windows setup screen covers the desktop.
_Avoid_: Health check
