# AGENTS.md

Each Scenario is verified by exactly one Click test, in addition to the unit tests. Build the ticket with TDD first. When its unit tests are green, write the Click test for every Scenario on the ticket's `Covers:` line, following the `click-test` skill, and run it with `clicktest run`. The ticket is not done until those Click tests pass.

## Find your way

- `README.md` — what this repo is and what works today.
- `GLOSSARY.md` — the vocabulary (Click test, Scenario, Spec, Target, and the front desk domain terms).
- `docs/adr/` — every decision recorded as an ADR, with its reasons and rejected options.
- `bash tests/run.sh` — the bash/PowerShell unit tests, under `tests/clicktest/` and `tests/azure/`.
- `dotnet test` — the C# unit tests, under `tests/FrontDesk.Core.Tests/` and `tests/PrComment.Core.Tests/`.
- `./clicktest`, with `CLICKTEST_TARGET` (or `--target`) naming the Target — the Run command: builds the app and runs the Click tests.
- The `setup-clicktest` skill — set up Click tests from nothing to a green `./clicktest run`: tools, logins, a Target, `clicktest.config`, a new app.
- The `click-test` skill — how to explore the running app, find elements by `AutomationId`, and write and run the Click test for a Scenario.
