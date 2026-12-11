# Design

## Context

This change depends on the machine-readable run report of `import-reporting`
(fields listed in proposal.md, Impact), the statuses and failed-records file
of `import-execution`, and the cmdlet of `import-command`. Locators from
`source-adapters` identify records inside one unchanged source.

## Goals / Non-Goals

**Goals:**

- Resuming after transient failures with zero risk of re-creating `Created`
  records.
- A clear split: `-ResumeFrom` for transient failures, failed-records file
  for data corrections.

**Non-Goals:**

- Automatic verification of `Unknown` records.
- Resuming when the source has changed.

## Decisions

### D1: Record identity = locator within a hash-verified source

The report stores the SHA-256 of the source file and each record's locator.
With an identical hash, locators identify the same records. Rejected:
matching records by content (several rows can be identical), and allowing
changed sources with a "best effort" locator match (an inserted row would
shift every following locator and could re-import created rows).

### D2: Selection = every record not Created, Empty or Unknown

This includes `Failed`, `Valid` (not attempted after `continueOnError =
false` or a declined confirmation) and `Invalid`. `Invalid` records are
validated again: with an unchanged source they normally stay invalid, but the
target list may have changed (for example a missing choice value was added),
so re-validating is cheap and correct. Selection happens right after reading,
before schema discovery, so the selection does not depend on the target.

### D3: Unknown requires a command-line statement

`-IncludeUnknown` is a switch on `Import-SPListData`, with no profile
equivalent (like `-Execute`). The confirmation prompt mentions how many
`Unknown` records are included. Rejected: automatic verification by querying
the list. There is no reliable key without duplicate detection, see
`add-dry-run-and-import-execution` D3.

### D4: Resume options

The previous report's source options (worksheet, delimiter, …) are reused, so
the same records are read. Command-line overrides of source options are
refused in a resume, because they would change locators. Conversion,
mapping and write options (`batchSize`, `continueOnError`, `culture`, …) may
be overridden, with normal precedence.

### D5: Failed-records file detection

A CSV source whose first four headers are exactly `Locator`, `Status`,
`IssueCodes`, `IssueMessages` is treated as a failed-records file, and those
columns are excluded from mapping. Rejected: a special parameter, which users
would forget, after which the metadata columns would surface as unmapped
noise, or as mapped data when the list has a `Status` field.

### D6: Performance as a design concern, not a requirement

The pipeline is measured with a benchmark script
(`build/Measure-Import.ps1`): 10,000 generated records through read →
validate → mocked write, per-stage timings printed. Results are recorded in
`docs/SESSION_LOG.md` together with the machine they ran on. Known levers, to
apply when the benchmark shows a need: lookup/user resolution caches (one
request per distinct value, already required by req-de.md §5.1 for lookups),
converters that avoid per-value regex compilation, `List[object]` instead of
array `+=`, and batch size. The benchmark is not part of `Invoke-Checks`, and
no timing is a gate, because CI and developer machines vary too much.

### D7: Details settled during implementation (2026-12-11)

- **Code location:** `src/Core/Resume.ps1`, dot-sourced like every other
  stage file. The module has no nested `.psm1` files.
- **Defaults from the report:** in a resume, the report supplies the source
  path, the site URL, the list and the source options. These sit below the
  profile and the command line, so `-ResumeFrom <report> -Execute` alone is
  enough. Precedence is defaults ← report ← profile ← command line.
- **Comparisons before anything is read or connected:**
  - Any effective source option (format, worksheet, header row, delimiter,
    encoding, record path) that differs from the report stops the run with
    `SPListImport.ResumeOptionNotAllowed`. A profile that repeats the same
    values is accepted. This is D4's "refuse source-option overrides",
    applied to every layer.
  - A differing site or list stops the run with
    `SPListImport.ResumeTargetMismatch`, naming both values. A changed
    source hash stops it with `SPListImport.ResumeSourceChanged`.
  - All three checks run before the source is read and before connecting.
    That is earlier than the spec's "before writing".
- **Other options are not reused.** Mapping, conversion and write options
  follow normal precedence and do not come from the previous report (D4).
  The user repeats the same profile or parameters. Re-validation makes a
  different setting safe: it can only reject records, never re-create
  them.
- **Selection by inclusion.** A record is processed only if the previous
  report lists its locator with status `Invalid`, `Valid`, `NotProcessed` or
  `Failed`, or `Unknown` with `-IncludeUnknown`. A record missing from the
  report is skipped, including one that was `Empty` before (it stays
  `Empty`). Resuming from a resumed run's report is therefore safe: records
  created two runs ago are not in that report.
- **Excluded `Unknown` records** are listed in the new report with status
  `Unknown` and the warning `resume-unknown-excluded`. A further resume
  still excludes them. The result object counts them as `Unknown`.
- **Nothing left:** when no record is selected, the run stops after
  reading. It does not connect, it writes its report with the note "Nothing
  remains to import", and it creates no item.
- **Report:** a new optional `resume` section holds the previous run ID,
  the previous report path, and the skipped and excluded counts. The report
  schema gets the section, and older reports stay valid.
- **`-IncludeUnknown` without `-ResumeFrom`** stops with
  `SPListImport.OptionInvalid`. A profile key `includeUnknown` or
  `resumeFrom` (outside `mapping`) is rejected with its own message, like
  `dryRun`.
- **D5 for every tabular format:** the failed-records header check applies
  to XLSX and TSV too, because users often save the corrected CSV from
  Excel as a workbook. A source column that the failed-records writer
  renamed to `<name> (source)` gets its original name back.

## Risks / Trade-offs

- [The report format is owned by another change] → task 1.1 checks the
  required fields first. If any is missing, an `import-reporting` change is
  needed before implementation continues.
- [Users who edit the source after a failure cannot use `-ResumeFrom`] →
  the error message points to the failed-records file path (D5) instead.
- [Hashing very large files costs time] → it is a single sequential read and
  negligible compared to SharePoint writes.

## Migration Plan

None. This is a new feature on top of existing reports.
