# Tasks

## 1. Options

- [ ] 1.1 Add `-ReportRetentionDays` and `-ReportRetentionRuns` (`[ValidateRange(1, [int]::MaxValue)]`, help text) to `Import-SPListData`, the option paths `options.reportRetentionDays`/`options.reportRetentionRuns` in `src/Core/Options.ps1`, and both keys in `schemas/import-profile.schema.json`; valid and invalid (0) profile fixtures; verify the profile and precedence tests pass

## 2. Selection and removal

- [ ] 2.1 Implement run discovery and selection in `src/Reporting/ReportRetention.ps1` (D1-D4): pattern match, grouping, age relative to the injected current start, keep-N ordering, protected current and resumed runs; Pester tests in a temp directory cover each spec scenario (30 days, keep 3, both rules, unrelated files and subdirectory untouched, old resumed run kept)
- [ ] 2.2 Remove selected runs with `ShouldProcess` per run, warnings on failure, and the summary (D5, D6); call it from the report stage after the run's files are written; tests cover `-WhatIf` (nothing removed, runs listed), a failing removal (warning, status unchanged) and the summary line
- [ ] 2.3 Document retention in `docs/reports.md` (options, what is never touched, one directory per job, `-WhatIf` first) and in `docs/profiles.md`; verify the examples match the tests

## 3. Wrap-up

- [ ] 3.1 README "Changed" note; run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass; update `TODO.md` (remove the "Later" item, add a Done entry)

## Workflow follow-up

- Archive after the user merges the implementation PR and after
  `add-import-reporting` is archived (that change waits for the tenant
  integration tests), so `import-reporting` has a main spec first.
