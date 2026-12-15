# Dry run and import execution

`Import-SPListData` runs every import as a **dry run** unless you pass
`-Execute`. A dry run and a real import run the same stages up to
[validation](validation.md); only a real import writes. In the default write
mode `insert` it only **adds** items with `Add-PnPListItem`; the write modes
`update` and `upsert` also change existing items with `Set-PnPListItem`
([updating existing items](#updating-existing-items)). It never deletes items
and never changes the list schema.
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
| `Updated` | the existing item `ItemId` was changed (write modes `update`, `upsert`) | — |
| `Failed` | SharePoint rejected the request; no item was created or changed | `write-failed` (error, with SharePoint's message) |
| `Unknown` | the request may or may not have created or changed an item | `write-outcome-unknown` (warning) |

The summary line reads `Created 248 item(s); 1 failed; 1 unknown.` In the
write modes `update` and `upsert` it reads
`Created 12 item(s); updated 230; 1 failed; 0 unknown.`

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

## Updating existing items

The write mode decides what a real import may write. Set it with
`-WriteMode` or the profile option `options.writeMode`; the parameter wins.

| Write mode | A record whose key matches an item | A record without a matching item |
|---|---|---|
| `insert` (default) | is created as a new item (keys are not looked at) | is created |
| `update` | updates that item | is invalid (`key-not-found`) |
| `upsert` | updates that item | is created |

`update` and `upsert` need **key fields** (`-KeyFields`, profile
`options.keyFields`): one or more mapped target fields whose values identify an
item, for example an article number, or a code plus a year. Key fields must be
Text, Number, Integer or single-value Choice fields. With several key fields an
item matches only when all of them are equal. How a key that is missing,
repeated in the source or found on several items is handled is in
[validation](validation.md#key-fields-update-and-upsert).

```powershell
Import-SPListData -Path ./articles.xlsx -SiteUrl https://contoso.sharepoint.com/sites/shop `
    -List Articles -WriteMode upsert -KeyFields ArticleNo -Execute
```

What an update changes:

- **Only mapped fields with a value.** An empty cell keeps the item's value;
  an unmapped field is never touched. An update cannot clear a field.
- **Only fields whose value differs.** The importer reads the matched items
  and compares each mapped value with the item's value. A record whose values
  are all equal gets the status **`Unchanged`** and is not written, so its
  item keeps its *Modified* date and version. Running the same import twice
  writes nothing the second time.
- Values that cannot be compared reliably always count as changed and are
  written: hyperlink/picture, managed metadata, and people that are added to
  the site by this run.
- Required fields need no value in an update record; the item already has one.
- Updates use `Set-PnPListItem -UpdateType Update`, so *Modified* and
  *Modified By* change and a new version is created where versioning is on.

The confirmation prompt and the dry run show how many items would be created,
updated and left unchanged, for example
`Write mode upsert: create 12 list item(s) and update 230 (18 unchanged, not written)`.
Every changed field, with its old and new value, goes to the
[updates file](reports.md#updates-file).

Things to know:

- **Index the first key field** on large lists. The importer finds items with
  one query on the first key field; on a list above the list view threshold
  (5,000 items) that field must be indexed, otherwise the run stops during
  validation, before anything is written (`SPListImport.KeyFieldNotIndexed`).
- **Last writer wins.** An item that someone changes between the dry run (or
  the read before writing) and the write is overwritten in the changed fields.
- **Permissions.** `update` needs the *Edit Items* permission on the list,
  `upsert` needs *Edit Items* and *Add Items*. Without them a real import
  stops before anything is written (`SPListImport.EditPermissionMissing`,
  `SPListImport.AddPermissionMissing`); a dry run warns
  ([permissions](sharepoint-connection.md#permissions-on-the-list)).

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
| `WriteMode` | `insert`, `update` or `upsert` | same |
| `Unchanged` | matched records with no changed field (write modes `update`, `upsert`) | same; never written |
| `Created`, `Updated`, `Failed`, `Unknown` | 0 | counts after writing |
| `UpdatesPath` | `$null` | path of the [updates file](reports.md#updates-file), or `$null` if nothing was updated |
| `FailedRecordsPath` | `$null` | path, or `$null` if nothing failed |
| `RunId`, `ReportPath`, `ReportFiles` | the run ID and the [report files](reports.md) | same |

### Details (`-IncludeDetails`)

With `-IncludeDetails`, the result also has these properties. Without it,
they are absent, so the result looks as above.

| Property | Content |
|---|---|
| `Mapping` | every source field with `SourceField`, `TargetInternalName`, `TargetDisplayName`, `TargetType` and `Origin` (how the target was chosen). A source field without a target has no `TargetInternalName`; a writable target field that no source field feeds has no `SourceField`. |
| `MappingIssues` | the mapping warnings and errors |
| `TargetFields` | the writable fields of the list: `InternalName`, `DisplayName`, `Type`, `Required` |
| `Records` | one entry per processed record, in source order: `Locator`, `Status`, `Action` (`Create` or `Update`), `ItemId`, `ChangedFields`, `Values` (converted, by target field) and `Issues`. In a real import, created records carry their item IDs. |

```powershell
$r = Import-SPListData -Path ./projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -IncludeDetails
$r.Records | Where-Object Status -eq 'Invalid' | Out-GridView
```

The switch works for dry runs and real imports and is a command-line
parameter only; a profile cannot set it. A run that stops with an error
returns no result, so it has no details either.

- **Values:** `Records` holds the converted values even without
  `-IncludeValuesInReport`. They are never written to the report or the log
  by this switch, but exporting the result object (for example with
  `Export-Csv` or `ConvertTo-Json`) writes them to a file.
- **Memory:** all records stay in memory as long as you keep the result.
  With very large sources, use the switch only when you need the details.
