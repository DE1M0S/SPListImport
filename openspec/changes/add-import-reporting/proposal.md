# Proposal

## Why

Every import, real or simulated, must leave a traceable record of what
happened to each source record: req-de.md FR-09, plus §7 "the items actually
created must be traceable". The report is also the input for resuming
failed imports (`import-resume`) and for the Phase 3 "extended reports".
Without a stable, machine-readable report format, every later feature would
invent its own.

## What Changes

- A **report is written for every run**: dry runs, real imports, and runs
  that abort after reading has started.
- **Run metadata:** run ID, start/end time (UTC), mode (dry run / execute),
  run status (completed / aborted with reason), tool version, source file
  (name, SHA-256 hash), target site URL, target list, and the effective
  options without secrets.
- **Counts:** records read, `Empty`, `Invalid`, `Valid`, `Created`,
  `Failed`, `Unknown`, and not processed (aborted runs).
- **Per record:** source locator (the generalized FR-09 "Excel row number"),
  outcome status, SharePoint item ID when created, and its issues (severity,
  code, field, message).
- **Formats:** JSON (canonical and complete, the input for resume) and CSV
  (records + issues) are always written. XLSX is written on request.
  **Decision:** JSON, which req-de.md lists as optional, is mandatory,
  because resume and a future C# port need a lossless format.
- **Privacy by default:** reports contain no source field values. An
  explicit opt-in adds the values of fields that have issues. Reports never
  contain secrets.
- **Logging decision:** plain PowerShell streams (Information, Verbose,
  Warning, Error), with no PSFramework (req-de.md §2.2 lists it as optional).
  The same privacy rules apply to log output.
- **Phase 3 "extended reports"** is covered by this change: XLSX with
  summary, records and issues sheets, and the full JSON detail. No further
  report types are planned.
- A JSON Schema for the JSON report, shipped in the repo
  (`schemas/import-report.schema.json`), versioned with `reportVersion`.

Out of scope: how records get their statuses (validation, execution and
resume changes); email or SharePoint upload of reports; report retention or
cleanup; HTML reports; localized (non-English) report text; log files
beyond the report itself (users can redirect PowerShell streams).

## Capabilities

### New Capabilities

- `import-reporting`: the per-run import report (content, formats,
  file naming, privacy rules) and the logging policy for console and stream
  output.

### Modified Capabilities

None.

## Impact

- Covers req-de.md **FR-09** fully. It covers the reporting side of **FR-07**
  (dry-run output written to the report), **FR-08** "log successful imports"
  and "save failed records separately" (the Failed/Unknown records are listed
  in their own CSV), the reporting side of **§7** (traceable created items, no
  secrets, minimal personal data), **§2.2** (PSFramework decision), and
  **§8 Phase 1** "CSV error report" and **Phase 3** "extended reports".
- Code: `src/Reporting/ImportReport.psm1`, `schemas/import-report.schema.json`,
  tests under `tests/Unit/Reporting/`. XLSX uses ImportExcel (already pinned).
- Interfaces other changes rely on: record statuses `Empty`, `Invalid`,
  `Valid`, `Created`, `Failed`, `Unknown`; the issue shape (severity, code,
  field, message, locator); the run ID; the `-ReportDirectory`,
  `-ReportFormat` and `-IncludeValuesInReport` parameters of
  `Import-SPListData` (owned by `import-command`).
- **Safety guarantees:** strengthens traceability (§7). The report is written
  even when a run aborts, and `Unknown` outcomes are listed explicitly rather
  than counted as failed. No effect on insert-only, the dry-run default or
  validation-first.
