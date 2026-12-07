# AGENTS.md

Each Scenario is verified by exactly one Click test, in addition to the unit tests. Build the ticket with TDD first. When its unit tests are green, write the Click test for every Scenario on the ticket's `Covers:` line, following the `click-test` skill, and run it with `clicktest run`. The ticket is not done until those Click tests pass.

- `./clicktest check|run|restore|explore`, with `--target` (or `CLICKTEST_TARGET`) naming the Target, `local` or `ssh://user@host[:port]`: the Run command. It builds what `clicktest.config` names and runs the Click tests.
- The `click-test` skill: explore the running app, find elements by `AutomationId`, write and run the Click test for a Scenario.
- The `setup-clicktest` skill: set up a machine and a Target to a green `./clicktest run`.
