# Known limitations

One running list. Each slice adds to it as it builds; the adoption guide (step 7 of the Spec's build order) links to it instead of collecting it from several places.

- **The inner loop and the outer loop run on different Windows versions.** (ticket 41) The inner loop's Target is Windows 11; the outer loop's hosted runner is Windows Server 2025 (`windows-2025`). UI Automation parity between the two is unverified, so a Click test can be green in one loop and red in the other. Accepted as a risk in [ticket 25](https://github.com/phassle/App-QA-POC/issues/25). This ticket proves only the outer loop; a later ticket (step 2 of the Spec's build order) proves the inner loop against the Azure Target.
