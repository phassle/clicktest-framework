# Every pull request shows each Scenario's screenshot: an evidence page in the artifact, and a branch per pull request for the comment

**Context.** The PR comment (ticket 47, ADR 0008) shows each Scenario's result and links to the Evidence artifact, a zip. In #67, two green runs on the Target left 24 byte-identical screenshots of a Windows setup screen, not the app: UI Automation passed the tests through the window on top. Nobody would have seen it without opening a screenshot. [Issue #69](https://github.com/phassle/App-QA-POC/issues/69) puts the screenshots in front of the reviewer on every pull request. The repo is private, so there is nowhere public to host a page.

**Decision.**

- `PrComment` writes `evidence.html` into the run's Evidence folder: per Scenario, its Given/When/Then, result and screenshot, embedded as a data URI, so the page is one file inside the artifact. It also runs by hand for an Inner loop run (`--spec 40 --page-only --evidence-dir evidence/<run-id>`).
- The workflow pushes the run's screenshots to `evidence-pr-<n>`, one commit with no parent, force-pushed, so each push replaces the previous run's screenshots. The comment shows each Scenario's screenshot from that commit (by its sha, so no stale cached image) and points to `evidence.html`. `evidence-branch-cleanup.yml` deletes the branch when the pull request closes.
- The push runs in its own job, the only one with `contents: write`. It copies PNG files out of the artifact and never runs the pull request's code. The job that builds and runs the pull request's code gets no write scope at all, and the comment moved to a third job with `pull-requests: write`.

**Considered options**

- **The page in the artifact only.** No write scope, no extra branch, but a reviewer has to download a zip to see any screenshot, which is the step that was skipped in #67.
- **GitHub Pages.** It opens straight from a link, but it needs a paid plan for a private repo, and a private repo's Pages site is public unless the account is on Enterprise, so the screenshots would be readable by anyone with the URL.
- **Screenshots committed to the pull request's own branch.** They would land in `develop` on merge and grow the history with every push.
