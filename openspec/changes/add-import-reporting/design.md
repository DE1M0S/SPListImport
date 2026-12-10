# Design

## Context

There is no code yet. Records arrive at reporting with their source locator
and read issues (`source-adapters`), validation issues (`record-validation`)
and write outcomes (`import-execution`). `import-resume` reads the JSON
report of an earlier run. ImportExcel 7.8.10 is pinned. The motivation is in
proposal.md.

## Goals / Non-Goals

**Goals:**

- One report model, rendered into JSON, CSV and XLSX, so the formats never
  disagree.
- A report that tools can read (stable keys, codes, schema) and people can
  read (CSV/XLSX that open in Excel).
- Report writing that cannot lose the outcome of records already written to
  SharePoint, even if the run aborts.

**Non-Goals:**

- Defining issue codes. Each producing change (conversion, validation,
  execution) owns its codes. Reporting only requires that they are stable
  and kebab-case.
- Report viewers or dashboards.

## Decisions

### D1: The JSON report is canonical, and the other formats are projections

The run builds a report object in memory and renders it at the end: JSON
first, then the CSVs, then XLSX if requested. Rejected: writing CSV rows
directly while importing. Formats could diverge, and CSV cannot hold nested
issues without loss.

JSON shape (abridged):

```json
{
  "reportVersion": 1,
  "run": { "id": "20261209T143012Z-7f3a", "mode": "Execute", "status": "Completed",
           "abortReason": null, "startedUtc": "...", "endedUtc": "...", "toolVersion": "0.1.0" },
  "source": { "fileName": "projects.xlsx", "path": "/home/user/projects.xlsx",
              "sha256": "...", "format": "xlsx" },
  "target": { "siteUrl": "https://contoso.sharepoint.com/sites/pmo", "list": "Projects" },
  "options": { "...effective options, authentication method name only..." },
  "counts": { "read": 100, "empty": 2, "invalid": 5, "valid": 0, "created": 90,
              "failed": 2, "unknown": 1, "notProcessed": 0 },
  "records": [ { "locator": { "display": "...", "parts": { "worksheet": "Import", "row": 17 } },
                 "status": "Created", "itemId": 342, "issues": [] } ]
}
```

`source.path` (the full local path) appears only in JSON, because resume needs
it. CSV and XLSX show only the file name, since they are the files people
forward. Empty records are counted but not listed (they carry no
information, and listing them would bloat the reports of sparse
worksheets).

### D2: Crash-safe writing for real imports

In `Execute` mode, an append-only journal (`<runId>.journal.jsonl`) gets one
line per record outcome as soon as the outcome is known. Rendering the final
reports reads the journal. If the process dies hard (crash, kill), the
journal still holds every `Created` item ID, and the next run of the tool or
`import-resume` can render a report from it marked `Aborted`. The journal is
deleted after the final reports are written successfully. Rejected: rewriting
the full JSON after every batch (O(n²) and still not atomic). Dry runs need
no journal, because nothing is written to SharePoint.

### D3: Run ID = UTC timestamp + 4 random hex characters, files created exclusively

Sortable by time and readable. Files are opened with `CreateNew` semantics,
so a collision fails loudly instead of overwriting, and the run then retries
with a new suffix. File names are `<runId>.report.json`, `<runId>.records.csv`,
`<runId>.issues.csv`, `<runId>.failed.csv`, `<runId>.report.xlsx`.

### D4: CSV dialect is fixed: UTF-8 with BOM, comma, RFC 4180 quoting

The BOM makes Excel detect UTF-8 (otherwise names with umlauts break).
Comma, not the culture's list separator, keeps the files machine-readable
in every locale. The XLSX format exists for people who want a perfect Excel
view. Multiple issue codes in one cell are joined with `;`.

### D5: Values only by opt-in, attached to issues

The opt-in (`-IncludeValuesInReport`) adds `sourceValue` to each issue that
names a field. Even then, no full record dumps are produced. Reason
(req-de.md §7): source data often contains names, e-mail addresses and HR
data, and reports are forwarded and kept. Rejected: always including values
(privacy), or masking values (masking rules per field type are complex and
still leak partially).

### D6: Plain PowerShell streams, no PSFramework

| | PowerShell streams | PSFramework |
|---|---|---|
| Extra dependency | none | yes (a pinned module, larger surface) |
| Redirect/suppress | standard (`*>`, `-InformationAction`, `-Verbose`) | its own configuration |
| Persistent log files | user redirection, plus our report | built in |
| C# port parity | maps to `ILogger` levels | no equivalent |

The report already is the persistent, structured record of a run, so the
main benefit of PSFramework (file logging) is redundant. Revisit if
unattended scheduled runs need rotating log files.

The choice of plain streams was confirmed by the user on 2026-12-09
(explore session).

### D6a: Report files: JSON and CSV always, XLSX on request via `-XlsxReport`

Every run writes the JSON report (canonical, needed by `import-resume`) and
the CSV reports. The XLSX workbook is written only when the user passes the
`-XlsxReport` switch. Confirmed by the user on 2026-12-09 (explore session).
Reasons: the CSVs already open correctly in Excel (D4); a dry run followed by
a real run would otherwise produce two workbooks per import; and headless or
Linux runs never touch XLSX rendering unless asked to. Because JSON and CSV
are not optional, the only remaining choice is XLSX on or off, so it is a
switch. Rejected: `-ReportFormat <string[]>` (suggests JSON or CSV could be
turned off), XLSX by default.

### D7: Messages and codes

Issue codes are kebab-case and stable across versions, and they are documented
by the change that introduces them. Messages are English sentences without
values (D5). Changing a code is a breaking change of the report format and
increments `reportVersion`.

## Risks / Trade-offs

- [Large imports (100k records) make a large in-memory report] → about a few
  hundred bytes per record, so tens of MB at most. That is acceptable.
  Streaming rendering from the journal is possible later without format
  changes.
- [XLSX rendering needs ImportExcel. Autosize needs libgdiplus on Linux] →
  never use `-AutoSize`; set fixed column widths.
- [The full local path in the JSON report may reveal user names in
  directory paths] → it is documented, and needed by resume. Users who
  forward reports should forward the CSV/XLSX.
- [The journal survives a crash and contains item IDs and locators, but no
  values] → it is under the same privacy rules as the report.

## Migration Plan

None. This is the first report format (`reportVersion` 1).

## Open Questions

- Resolved 2026-12-09: logging and report formats (see D6 and D6a).
- Should the tool clean up old reports (retention)? This is deferred. Users
  manage the report directory, and the default `reports/` is git-ignored in
  this repository.

## Implementation notes (2026-12-10)

- **Files:** `src/Reporting/ReportFiles.ps1` (run ID, exclusive files, CSV
  writer), `src/Reporting/ImportReport.ps1` (model, renderers, journal) and
  `src/Reporting/ReportStage.ps1` (`Write-ImportReport`), not
  `ImportReport.psm1`: the module dot-sources internal `.ps1` files. Tests in
  `tests/Unit/Reporting/ImportReport.Tests.ps1`.
- **Overlap with import-execution, resolved by rewording two requirements:**
  - The failed CSV of "CSV reports" *is* import-execution's failed-records
    file, now named `<runId>.failed.csv`. It keeps the original source
    values (import-execution D4: it is the input for correction), so "No
    source values by default" got a separate requirement "Failed-records
    file holds source values" as the one exception. Rejected: a second,
    value-free failed CSV (two files listing the same records), and dropping
    the values from the failed-records file (it would no longer be
    re-importable).
  - The dry-run requirement "Dry run output" said the output shows converted
    values; reporting forbids values in log output by default. Now the run
    output (`Context.Output`) holds them, and the console shows them only
    with `-IncludeValuesInReport` (verbose stream).
- **Run ID collisions (D3):** only the first file of a run (the journal in a
  real import, otherwise the JSON report) retries with a new suffix; a
  collision on a later file throws `SPListImport.ReportFileExists`.
- **Not processed:** a record without a status (aborted before validation),
  or still `Valid` after a real import (writing stopped by
  `continueOnError`, or aborted), is listed as `NotProcessed` and counted in
  `notProcessed`. Empty records are only counted.
- **Aborts:** the engine wraps everything from reading to the run output;
  on an exception it writes the report with `Aborted` and the exception
  message as the reason, then rethrows. Failures before reading (source and
  site checks) write no report.
- **Journal (D2):** first line = the report model before writing (status
  `Aborted`), then one line per outcome, flushed to disk per chunk. The run
  holds the file open without sharing write access; the next run renders
  journals it can open exclusively (skips those of running imports) and
  deletes them; a journal whose JSON report already exists is just deleted.
  A torn last line is ignored.
- **Report notes:** `notes` (an addition to the D1 shape) carries the
  `Unknown` warning, the dry-run statement and the abort count, so the
  "report summary warns" requirement holds in every format.
- **Options in the report** are an allowlist (`source` without the path,
  `mapping`, `options`, `run` report settings, `authenticationMethod`);
  the `connection` section is never read.
- **Information stream:** `-InformationAction SilentlyContinue` hides the
  messages, but redirection (`6>&1`) still captures them; the test proves
  the routing with `Ignore`.
- **End-to-end:** with the last stub gone, `tests/Unit/EndToEnd.Tests.ps1`
  (V1 flow: dry run, then `-Execute`) is no longer skipped.
