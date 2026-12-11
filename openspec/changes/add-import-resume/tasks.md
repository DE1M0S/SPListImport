# Tasks

Prerequisites: `add-module-skeleton-and-import-command`,
`add-dry-run-and-import-execution` and the `import-reporting` change are
implemented.

## 1. Report contract

- [x] 1.1 Check that the machine-readable run report contains the source name and SHA-256, source options, target site and list, and per-record locator, status and item ID. Verify with a Pester test that reads a generated report and asserts these fields (if any is missing, stop and raise an `import-reporting` change)

## 2. Resume selection

- [x] 2.1 Add `-ResumeFrom` and `-IncludeUnknown` to `Import-SPListData` (no profile equivalents; design D3). Verify with Pester tests that a profile key `includeUnknown` is rejected
- [x] 2.2 Implement the source hash check and the target check (D1). Verify with Pester tests: an edited source stops before `Connect-PnPOnline` is invoked, and a different list stops before writing
- [x] 2.3 Implement record selection (D2) and the `Unknown` exclusion and inclusion. Verify with Pester tests for the 700/280/20 example, the all-created example and both `Unknown` scenarios
- [x] 2.4 Implement option handling (D4): reuse source options, refuse source-option overrides, allow the others. Verify with Pester tests
- [x] 2.5 Reference the previous report in the new report and mention included `Unknown` records in the confirmation prompt. Verify with Pester tests
- [x] 2.6 Take `-ResumeFrom` and `-IncludeUnknown` off the reserved-parameter table (`src/Core/ReservedParameters.ps1`, change `reject-unimplemented-parameters`) and remove the "Not implemented yet" marker from their help. Verify with `tests/Unit/Core/ReservedParameters.Tests.ps1` (update its expected parameter list) and a Pester test that `-ResumeFrom` reaches the resume logic

## 3. Failed-records file re-import

- [x] 3.1 Implement failed-records file detection and the exclusion of its metadata columns from mapping (D5). Verify with a Pester test that re-imports a failed-records CSV produced by `import-execution` into a mocked list that has a `Status` field

## 4. Performance benchmark

- [x] 4.1 Write `build/Measure-Import.ps1` (10,000 generated records, mocked PnP, per-stage timings; D6). Verify it runs in the Nix dev shell and record the baseline numbers in `docs/SESSION_LOG.md`

## 5. Documentation and integration check

- [x] 5.1 Document resume vs. failed-records re-import, and the `Unknown` verification procedure, in `docs/resume.md` (user docs are flat under `docs/`). Verify the examples match the tested behavior
- [ ] 5.2 Add an integration test that interrupts an import (mock-free: `continueOnError = false` with one record that fails on the server) and resumes it. Verify that no item is created twice (compare item counts and the snapshot test from `import-safety`)
- [x] 5.3 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
