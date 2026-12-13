# Resuming an import and re-importing failed records

An import can end part-way. A batch may be throttled, a session may expire,
the network may drop, or a run with `-ContinueOnError $false` may stop at the
first failed batch. Running the same import again would create a second
item for every record that was already imported. SPListImport offers two
ways to finish the job instead:

| Situation | Use |
|---|---|
| The failures were **transient** (throttling, timeouts, a stopped run) and the source file is unchanged | `-ResumeFrom <report>`: re-runs the import and skips everything that was already created |
| The **data** was wrong and you corrected it | Re-import the run's **failed-records file** (`<runId>.failed.csv`) as an ordinary source |

Both are normal runs: a dry run unless you add `-Execute`, a confirmation
before anything is written, and a report of their own.

## Resume with -ResumeFrom

Every run writes `<runId>.report.json` into the report directory (default
`./reports`). Give that file to `-ResumeFrom`:

```powershell
# First a dry run: shows which records the resume would write.
Import-SPListData -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json

# Then the real resume.
Import-SPListData -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json -Execute
```

The report supplies the source file, the site, the list and the source
options (worksheet, header row, delimiter, encoding), so `-ResumeFrom` with
the sign-in parameters (`-ClientId`, or `-Connection`) is enough. If you give
any of these again, they must match the report.

The report also supplies the **write mode and key fields**
([updating existing items](import-execution.md#updating-existing-items)); a
report from before write modes (`reportVersion` 1) means `insert`. A resume
cannot change them: a different `-WriteMode` or `-KeyFields` stops it with
`SPListImport.ResumeOptionNotAllowed`.

Mapping, conversion and the other write options do **not** come from the report. Give
the same profile or parameters as in the first run, for example the same
`-ProfilePath` or `-Culture de-DE`. You may change them, for example a smaller
`-BatchSize` after throttling. Every resumed record is validated again, so a
changed option can only reject records, never re-create them.

### Which records are processed

| Status in the earlier report | In the resume |
|---|---|
| `Created` | **never** processed again |
| `Updated`, `Unchanged` | **never** processed again |
| `Failed` | processed again |
| `NotProcessed` (not attempted, for example after a stop with `-ContinueOnError $false`) | processed |
| `Valid` (a dry-run report) | processed |
| `Invalid` | validated again (the list may have changed, for example a new choice value) |
| `Unknown` | **excluded**, unless you give `-IncludeUnknown` (see below) |
| not listed (empty rows) | not processed |

Example: a run of 1,000 records created 700, failed on 280 (throttled) and
did not attempt the last 20. The resume processes exactly those 300 and
writes none of the 700 again. Its confirmation prompt says so:

```text
Create 300 list item(s) (resuming run 20261209T143012Z-7f3a: 700 record(s) it created are skipped)
```

If nothing is left (every record was created), the resume stops after
reading, does not connect, and its report notes "Nothing remains to import."

You can resume from a resumed run's report as well. That report lists only
the records the resume processed, so records created two runs ago stay
skipped.

### Checks before anything is read or connected

| Error ID | Cause and fix |
|---|---|
| `SPListImport.ResumeReportNotFound` | the `-ResumeFrom` path does not exist |
| `SPListImport.ResumeReportInvalid` | the file is not a `<runId>.report.json` of SPListImport (the message names what is missing) |
| `SPListImport.ResumeSourceChanged` | the source file's content differs from the earlier run (SHA-256). Records are found by their position (row or line), so an edited file could re-import created rows. Import the corrected data from the failed-records file instead. The message names it if it is next to the report |
| `SPListImport.ResumeTargetMismatch` | a different site or list was given; the message names both |
| `SPListImport.ResumeOptionNotAllowed` | a source option (format, worksheet, header row, delimiter, encoding, record path), the write mode or the key fields differ from the earlier run |
| `SPListImport.OptionInvalid` | `-IncludeUnknown` without `-ResumeFrom` |

A moved or renamed source file is fine as long as its content is unchanged:
give its new path with `-Path`.

## Unknown records

A record is `Unknown` when SharePoint's answer did not say whether its item
was created, for example when a batch request timed out. The item may or may
not exist. A resume therefore **excludes** these records by default. They
appear in the new report with status `Unknown` and the warning
`resume-unknown-excluded`, and the report notes how many were excluded.

To decide, check the list:

1. Open the earlier run's `<runId>.failed.csv`. Its rows with status
   `Unknown` are the records in question, with their original values.
2. Look for their items in the list. For example, filter the list view by
   the creation time of the run (the run ID starts with its UTC start time),
   or query it:

   ```powershell
   Get-PnPListItem -List Projects -PageSize 500 |
       Where-Object { $_['Created'] -ge [datetime] '2026-12-09T14:30:12Z' } |
       ForEach-Object { $_['Title'] }
   ```

3. Then:
   - **None of them exists:** resume with `-IncludeUnknown`. They are
     processed like `Failed` records, and the confirmation prompt says how
     many are included.

     ```powershell
     Import-SPListData -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json -IncludeUnknown -Execute
     ```

   - **All of them exist:** resume without `-IncludeUnknown`.
   - **Some exist:** do not use `-IncludeUnknown`, which includes all of
     them. Delete the rows of the existing items from a copy of the
     failed-records file and import that copy (next section).

`-IncludeUnknown` is your statement that you checked the list. It exists
only on the command line. A profile cannot set it, and a profile key
`includeUnknown` or `resumeFrom` is rejected.

## Re-import a failed-records file

After a real import with `Failed` or `Unknown` records, the report directory
also holds `<runId>.failed.csv`. It has one row per such record, with these
columns: `Locator`, `Status`, `IssueCodes`, `IssueMessages`, and then the
original source columns.

1. Correct the values in the source columns. Delete rows you do not want to
   import.
2. Import the file like any other source:

   ```powershell
   Import-SPListData -Path ./reports/20261209T143012Z-7f3a.failed.csv `
       -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects
   ```

The importer recognizes the file by its first four column names and never
maps those four columns to list fields, even if the list has a `Status`
field. If your source had a column with one of these names, the failed-records
file calls it `<name> (source)`, for example `Status (source)`. On re-import
it gets its original name back, so it maps as before. This also works when
you save the corrected file from Excel as a workbook (`.xlsx`).

Re-importing a failed-records file is a new import, not a resume: nothing
is skipped. Use it only for records that are not in the list.

## The report of a resume

The JSON report of a resumed run has a `resume` section (see
[reports.md](reports.md) and `schemas/import-report.schema.json`):

```json
"resume": {
  "previousRunId": "20261209T143012Z-7f3a",
  "previousReport": "/srv/imports/reports/20261209T143012Z-7f3a.report.json",
  "selected": 300,
  "skippedCreated": 700,
  "skippedUpdated": 0,
  "skippedNotListed": 0,
  "includedUnknown": 0,
  "excludedUnknown": 0
}
```

The result object carries the earlier run's ID in `ResumedFrom`. Its
`Unknown` count includes the excluded `Unknown` records, so a script sees
that they still need attention.
