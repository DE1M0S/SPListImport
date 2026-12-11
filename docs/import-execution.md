# Dry run and import execution

`Import-SPListData` runs every import as a **dry run** unless you pass
`-Execute`. A dry run and a real import run the same stages up to
[validation](validation.md); only a real import writes, and it only ever
**adds** items with `Add-PnPListItem`. It never updates or deletes items and
never changes the list schema.
Normative behavior: the `import-execution` spec
(`openspec/changes/add-dry-run-and-import-execution/specs/` until the change
is archived, then `openspec/specs/import-execution/`).

```text
read -> connect -> schema -> mapping -> conversion + resolvers -> validation
                                                                   |
                    dry run (default): output, nothing written <---+
                    -Execute + confirmation: add users, write Valid records,
                                             failed-records file
```

## Dry run

```powershell
Import-SPListData -Path ./tasks.csv -SiteUrl https://contoso.sharepoint.com/sites/pmo `
    -List Tasks -Culture de-DE
```

A dry run reads the list and its schema, resolves people, lookups and terms
with **read-only** lookups, validates every record and then stops. Its
output:

- the information line
  `Dry run: 4 record(s) read: 2 valid, 2 invalid, 0 empty. Nothing was written.`
- every issue with its locator, for example
  `tasks.csv, line 4 [Due] Error date-invalid: ...` (information stream,
  shown with `-InformationAction Continue`);
- the converted values of every record, only with `-IncludeValuesInReport`
  (verbose stream, `-Verbose`; see [privacy](reports.md#privacy));
- the result object, with `IsDryRun = $true` and the counts.

Example: with `-Culture de-DE`, the cell `1.234,50` of a Number column becomes
`1234.5`; with `-IncludeValuesInReport -Verbose` the dry run shows it as the
record's converted value.

A user who is not yet a member of the site is reported with the warning
`user-will-be-added` and is **not** added; a real import adds such users once,
right before writing. A dry run predicts the real import: the same records
are invalid, with the same issue codes.

## Real import

```powershell
Import-SPListData -Path ./tasks.csv -SiteUrl https://contoso.sharepoint.com/sites/pmo `
    -List Tasks -Culture de-DE -Execute
```

`-Execute` asks for confirmation (`-Confirm:$false` skips it in scripts;
`-WhatIf` gives a dry run). Then only **Valid** records are written, in
source order. Invalid and empty records are never sent. Every written record
gets one of three outcomes:

| Status | Meaning | Issue |
|---|---|---|
| `Created` | the item exists; its ID is in the record's `ItemId` | — |
| `Failed` | SharePoint rejected the request; no item was created | `write-failed` (error, with SharePoint's message) |
| `Unknown` | the request may or may not have created an item | `write-outcome-unknown` (warning) |

The summary line reads `Created 248 item(s); 1 failed; 1 unknown.`

### Unknown outcomes

A record is `Unknown` when its batch was interrupted (for example a lost
connection or a timeout after the request was sent), when SharePoint reported
success without an item ID, or when the batch results could not be matched
to the requests. The importer does **not** guess and does **not** retry such
records, because a retry could create a duplicate. It warns:

```text
2 record(s) have an unknown outcome: their items may or may not exist. Check the list for them before re-importing them; they were not retried.
```

Check the list for these records before you import them again. The
failed-records file lists them.

### Batch size

`-BatchSize` (profile `options.batchSize`, default 100, allowed 1–1000) sets
how many items go into one PnP batch. A value outside the range stops the run
before connecting.

| Batch size | Trade-off |
|---|---|
| 100 (default) | fast; one request per batch. If a batch is interrupted, all its records become `Unknown`. |
| larger (up to 1000) | fewer progress steps; PnP still sends at most 100 requests per HTTP call, so an interruption can make up to the whole batch `Unknown`. |
| 1 | one request per record, without a batch: slowest, but an interruption affects only one record. Use it when traceability matters more than speed. |

### Continue on error

By default (`-ContinueOnError $true`, profile `options.continueOnError`) the
import writes every batch. With `-ContinueOnError $false` it stops after the
first batch that has a `Failed` or `Unknown` record. The remaining records
are not attempted. The result object still counts them as `Valid`, and the
report lists them as `NotProcessed` (see [reports.md](reports.md)):

```text
Writing stopped after batch 1 of 3 because it had failed or unknown records and continueOnError is false. 30 valid record(s) were not attempted and stay Valid.
```

With batch size 1 this stops at the first failed record.

## Failed-records file

After a real import with `Failed` or `Unknown` records, the importer writes
`<runId>.failed.csv` into the report directory
(`-ReportDirectory`, profile `run.reportDirectory`, default `./reports`) and
puts its path in the result's `FailedRecordsPath`. Like every
[report file](reports.md), it is named with the run ID and never overwrites a
file. No file is written for a dry run or when every record was created.

To import corrected records, edit the file and import it as the source: its
first four columns are recognized and never mapped
([resume.md](resume.md#re-import-a-failed-records-file)).

Columns: `Locator`, `Status`, `IssueCodes` (joined with `; `),
`IssueMessages` (joined with ` | `), then the **original** source columns in
source order. Lists are joined with `multiValueDelimiter`. A source column
named like one of the fixed columns gets the suffix ` (source)`. The file is
UTF-8 with BOM (Excel detects it) and can be fixed and imported again as a
CSV source.

The file contains source data, also without `-IncludeValuesInReport`. Keep it
local; reports are git-ignored.

## Result object

| Property | Dry run | Real import |
|---|---|---|
| `IsDryRun` | `$true` | `$false` |
| `Valid`, `Invalid`, `Empty` | counts after validation | same |
| `Created`, `Failed`, `Unknown` | 0 | counts after writing |
| `FailedRecordsPath` | `$null` | path, or `$null` if nothing failed |
| `RunId`, `ReportPath`, `ReportFiles` | the run ID and the [report files](reports.md) | same |
