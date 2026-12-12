# Proposal

## Why

Every run, dry runs included, writes its report files to the report
directory (`./reports` by default), and nothing ever removes them. A
scheduled daily import accumulates hundreds of files a year, each possibly
holding source values (`failed.csv`, or every value with
`-IncludeValuesInReport`), which also conflicts with the goal of keeping
personal data no longer than needed. Deferred as "Later: report
retention/cleanup" in `TODO.md`.

## What Changes

- Two opt-in options on `Import-SPListData` and in profiles:
  - `-ReportRetentionDays N` / `options.reportRetentionDays`: remove runs
    that started more than N days before the current run.
  - `-ReportRetentionRuns N` / `options.reportRetentionRuns`: keep only the
    newest N runs, the current one included.
  Either or both can be set; a run is removed if any set rule says so.
  Without them nothing is removed (current behavior).
- Cleanup happens at the end of a run, after its own report files are
  written, in dry runs and real imports alike. It removes only complete
  runs: all files named `<runId>.<kind>` directly in the report directory.
  Other files and subdirectories are never touched.
- The current run, and the run named by `-ResumeFrom`, are never removed.
- `-WhatIf` lists what would be removed and removes nothing. A file that
  cannot be removed gives a warning; it never changes the run's status.

## Capabilities

### New Capabilities

- `report-retention`: opt-in removal of earlier runs' report files from
  the report directory: selection rules, what is protected, and how
  removal is reported.

### Modified Capabilities

- `import-profiles`: adds the options `reportRetentionDays` and
  `reportRetentionRuns`.

The report files themselves are defined by `import-reporting` (still in the
active change `add-import-reporting`), which is unchanged: retention reads
its run-ID file naming but does not change it. This change should be
archived after `add-import-reporting`, so that the capability it builds on
has a main spec. Historical source: req-de.md §7 (reports), which did not
address retention.

Out of scope: retention for files outside the report directory (for
example, `-SaveProfile` output or source files, which are never modified),
a separate cleanup cmdlet, size-based rules, and archiving or compressing
old reports.

## Impact

- Safety guarantees: insert-only, dry-run default and validation-first are
  unchanged; cleanup never contacts SharePoint. Traceability: removing a
  run's report removes its trace, which is why the options are opt-in,
  protect the current and resumed runs, and honor `-WhatIf`.
- Code: new `src/Reporting/ReportRetention.ps1`, called from the report
  stage; `src/Core/Options.ps1`, `src/SPListImport.psm1` (parameters),
  `schemas/import-profile.schema.json`.
- Docs: `docs/reports.md` (new section), `docs/profiles.md`, README.
