# Import reports

Every run of `Import-SPListData` that has started reading the source writes a
report: dry runs and real imports, completed and aborted runs. The report
says, for every source record, what happened to it.
Normative behavior: the `import-reporting` spec
(`openspec/changes/add-import-reporting/specs/` until the change is
archived, then `openspec/specs/import-reporting/`). The JSON format is
defined by [`schemas/import-report.schema.json`](../schemas/import-report.schema.json).

## Files

Reports go to the report directory: `-ReportDirectory`, or `./reports` in the
current directory by default (created if missing). Every file of a run starts
with the **run ID**: the UTC start time plus 4 random hex characters, for
example `20261209T143012Z-7f3a`. Files are never overwritten.

| File | When | Content |
|---|---|---|
| `<runId>.report.json` | always | the complete report (canonical; input for resume) |
| `<runId>.records.csv` | always | one row per record |
| `<runId>.issues.csv` | always | one row per issue |
| `<runId>.failed.csv` | real import with `Failed` or `Unknown` records | those records with their **original source values**, to correct and re-import ([details](import-execution.md#failed-records-file)) |
| `<runId>.updates.csv` | real import that updated items | one row per changed field, with the **old and new value** ([details](#updates-file)) |
| `<runId>.report.xlsx` | with `-XlsxReport` | sheets `Summary`, `Records`, `Issues` (header rows, filters) |
| `<runId>.journal.jsonl` | during a real import only | crash safety, see below |

At the end of the run, the console shows a summary line and the path of every
file (information stream):

```text
Report (Execute, Completed): 100 read, 2 empty, 5 invalid, 0 valid, 90 created, 2 failed, 1 unknown, 0 not processed.
Report file: ./reports/20261209T143012Z-7f3a.report.json
```

In the write modes `update` and `upsert` the line ends with
`..., 0 not processed, 230 updated, 18 unchanged.`

The result object has `RunId`, `ReportPath` (the JSON report) and
`ReportFiles`.

## Statuses and counts

| Status | Meaning |
|---|---|
| `Empty` | all cells empty; counted, but not listed |
| `Invalid` | has at least one error; never written |
| `Valid` | passed validation (dry run) |
| `Unchanged` | matched an item whose values already equal the record's (write modes `update`, `upsert`); not written; `itemId` is the item |
| `Created` | the item exists; `itemId` is its ID |
| `Updated` | the existing item `itemId` was changed; `changedFields` names the fields |
| `Failed` | SharePoint rejected it; no item was created or changed |
| `Unknown` | the item may or may not exist: check the list before any retry |
| `NotProcessed` | the run ended before this record got its outcome (aborted run, or a real import that stopped with `continueOnError = false`) |

The counts (`read`, `empty`, `invalid`, `valid`, `unchanged`, `created`,
`updated`, `failed`, `unknown`, `notProcessed`) add up to `read`. `Unknown` is never counted as
`Failed` or `Created`; when there are such records, `notes` carries a warning.

## JSON report

Example (fictional):

```json
{
  "reportVersion": 2,
  "run": {
    "id": "20261209T143012Z-7f3a",
    "mode": "Execute",
    "status": "Completed",
    "abortReason": null,
    "startedUtc": "2026-12-09T14:30:12.000Z",
    "endedUtc": "2026-12-09T14:31:40.250Z",
    "toolVersion": "0.1.0"
  },
  "source": {
    "fileName": "projects.xlsx",
    "path": "/home/adele/imports/projects.xlsx",
    "sha256": "9f2c1e0b5a7d4c3e8f6a1b2c3d4e5f60718293a4b5c6d7e8f9a0b1c2d3e4f5a6",
    "format": "xlsx"
  },
  "target": {
    "siteUrl": "https://contoso.sharepoint.com/sites/pmo",
    "list": "Projects"
  },
  "options": {
    "authenticationMethod": "Interactive",
    "source": { "format": null, "worksheet": "Import", "headerRow": null, "delimiter": null, "encoding": null, "recordPath": null },
    "mapping": {},
    "options": { "culture": "de-DE", "multiValueDelimiter": ";", "dateFormats": [], "batchSize": 100, "continueOnError": true, "lookupKeyFields": {}, "duplicateCheckFields": [], "writeMode": "upsert", "keyFields": ["Code"] },
    "run": { "execute": true, "reportDirectory": "./reports", "xlsxReport": false, "includeValuesInReport": false }
  },
  "counts": { "read": 4, "empty": 0, "invalid": 1, "valid": 0, "unchanged": 0, "created": 1, "updated": 1, "failed": 0, "unknown": 1, "notProcessed": 0 },
  "usersAdded": [],
  "notes": [
    "1 record(s) have the status Unknown: their items may or may not exist in the list. Check the list for them before any retry; they were not retried."
  ],
  "records": [
    {
      "locator": { "display": "projects.xlsx, worksheet Import, row 17", "parts": { "worksheet": "Import", "row": 17 } },
      "status": "Created",
      "action": "Create",
      "itemId": 342,
      "changedFields": [],
      "issues": []
    },
    {
      "locator": { "display": "projects.xlsx, worksheet Import, row 18", "parts": { "worksheet": "Import", "row": 18 } },
      "status": "Updated",
      "action": "Update",
      "itemId": 57,
      "changedFields": ["Status", "DueDate"],
      "issues": []
    },
    {
      "locator": { "display": "projects.xlsx, worksheet Import, row 19", "parts": { "worksheet": "Import", "row": 19 } },
      "status": "Invalid",
      "action": null,
      "itemId": null,
      "changedFields": [],
      "issues": [
        { "severity": "Error", "code": "choice-invalid", "field": "Status", "message": "A value for the choice field 'Status' is not one of its choices (Open, Closed)." }
      ]
    },
    {
      "locator": { "display": "projects.xlsx, worksheet Import, row 20", "parts": { "worksheet": "Import", "row": 20 } },
      "status": "Unknown",
      "action": "Create",
      "itemId": null,
      "changedFields": [],
      "issues": [
        { "severity": "Warning", "code": "write-outcome-unknown", "field": null, "message": "It is not known whether the item was created (the batch was interrupted: The operation has timed out.). Check the list before re-importing this record." }
      ]
    }
  ]
}
```

- `action` is what validation planned for the record: `Create`, `Update`
  (a matched item; `itemId` is that item even if the write failed) or
  `null` (invalid, unchanged or empty). `changedFields` lists the internal
  names of the fields an update changes, never their values. Both were added
  in `reportVersion` 2, together with the statuses `Unchanged` and `Updated`
  and the counts `unchanged` and `updated`; a version 1 report is still
  accepted by resume and means write mode `insert`.
- `usersAdded` lists the users SharePoint added to the site's user list
  because person fields refer to them (real imports only; see
  [safety](safety.md#the-one-side-effect-users-added-to-the-site)).
- `displayNameMatches` is present only when person values were matched by
  display name (`options.resolveUserDisplayNames`): `values` (how many
  values) and `distinctNames` (how many different names), never the names.
  `notes` then says, for example: "2600 person value(s) were matched by
  display name (410 distinct name(s)); check them before a real import."
  ([resolvers](resolvers.md#display-names-opt-in)).
- `resume` is present only in a resumed run: the earlier run, its report,
  and how many records were selected, skipped or excluded
  ([resume.md](resume.md#the-report-of-a-resume)).
- `source.skippedNested` is present only for a JSON or XML source with
  content that is not imported (arrays of objects, repeated nested
  elements, mixed content): each path, such as `history` or `owner.roles`,
  with the number of records it occurs in
  ([JSON](sources/json.md#arrays-of-objects-not-imported),
  [XML](sources/xml.md#repeated-nested-elements-and-mixed-content-not-imported)).
- `source.path` (the full local path) is only in the JSON report, because
  resume needs it. CSV and XLSX show only the file name; forward those.
- Issue codes are stable and kebab-case; they are documented with the stage
  that raises them ([conversion](conversion.md), [resolvers](resolvers.md),
  [validation](validation.md), [execution](import-execution.md)). Changing a
  code or a key increments `reportVersion`.

## CSV reports

UTF-8 with BOM (Excel detects it), comma-separated whatever the culture,
RFC 4180 quoting, with a header row even when there are no rows.

- `records.csv`: `RunId`, `Locator`, `Status`, `ItemId`, `ChangedFields`
  (joined with `;`), `IssueCodes` (joined with `;`), `FirstErrorMessage`.
- `issues.csv`: `RunId`, `Locator`, `Severity`, `Code`, `Field`, `Message`,
  plus `SourceValue` when values are opted in.

## Updates file

After a real import that updated at least one item, `<runId>.updates.csv`
records what changed, so a wrong update can be checked and undone by hand.
Its path is in the result's `UpdatesPath`. It has one row per changed field:

| Column | Content |
|---|---|
| `RunId` | the run ID |
| `Locator` | the source record, e.g. `projects.xlsx, worksheet Import, row 18` |
| `ItemId` | the updated item |
| `Field` | internal name of the changed field |
| `OldValue` | the item's value before the update |
| `NewValue` | the value written |

Values are written as text: dates as UTC (`2026-12-09T14:30:12Z`), lookups and
people as `ID (label)` (a person added to the site by this run as the login
name), managed metadata as `Label|term GUID`, lists joined with `; `. Only `Updated` records are listed; a `Failed` or
`Unknown` update is in the failed-records file instead. Same format as the
other CSV files.

## Privacy

By default, reports and console output contain **no source or converted
values**: issue messages describe the problem without quoting the value
(for example "The user for the field 'Owner' was not found."). Source data often holds
names, e-mail addresses and HR data, and reports get forwarded.

`-IncludeValuesInReport` opts in: every issue that names a field then carries
that field's source value (`sourceValue` in JSON, `SourceValue` in
`issues.csv`), and a dry run shows each record's converted values on the
verbose stream (`-Verbose`). Even then, reports never contain whole records.

The exceptions are `<runId>.failed.csv` and `<runId>.updates.csv`. The
failed-records file exists to correct and re-import the failed records, so it
holds their original values; it is only written after a real import with
failures. The updates file exists to check and undo updates, so it holds the
old and new values of every changed field, also without
`-IncludeValuesInReport`; it is only written after a real import that updated
items. Keep it local; the `reports/` directory is
git-ignored in this repository.

Reports and console output never contain passwords, client secrets, tokens,
certificate keys or connection objects: the options in the report are an
allowlist, and authentication is recorded by method name only.

## Removing old reports (retention)

Nothing removes report files unless you ask for it. A daily import otherwise
collects hundreds of runs a year, some with source values in them
(`failed.csv`, or every value with `-IncludeValuesInReport`). Two options
remove earlier runs at the end of a run. Normative behavior: the
`report-retention` spec.

| Parameter | Profile key | Removes |
|---|---|---|
| `-ReportRetentionDays N` | `options.reportRetentionDays` | runs that started more than N days before this run |
| `-ReportRetentionRuns N` | `options.reportRetentionRuns` | all but the N newest runs, this run included |

Both values are whole numbers of at least 1. With both set, a run is removed
if either rule selects it. A value on the command line overrides the
profile.

```powershell
# See what would go, then let a weekly job keep 90 days of reports
Import-SPListData -ProfilePath ./weekly.json -ReportRetentionDays 90 -WhatIf -InformationAction Continue
Import-SPListData -ProfilePath ./weekly.json -ReportRetentionDays 90 -Execute -Confirm:$false
```

- **What counts as a run:** all files named `<runId>.<kind>` directly in the
  report directory, grouped by run ID. The start time comes from the run ID,
  not from file dates, so copying a report directory does not change what is
  removed. A run is always removed with all its files.
- **Never touched:** files with other names (`notes.txt`), subdirectories and
  everything in them, the current run, and the run named by `-ResumeFrom`
  (even when it is older than the limit). A resumed run still takes one of
  the places of `-ReportRetentionRuns`.
- **When:** after the run's own report files are written, in dry runs and
  real imports alike, also after an aborted run. It never contacts
  SharePoint.
- **`-WhatIf`** lists every run that would be removed and removes nothing.
  `-Confirm` asks once per run. Without `-Confirm`, removal does not ask,
  even though a real import asks for its own confirmation.
- **Failures:** a file that cannot be removed (for example, open in another
  program) gives a warning with its path; the other files are still removed
  and the run's result does not change.
- **Summary** (information stream, tag `ReportRetention`), after the report
  file paths:

  ```text
  Report retention: 2 earlier runs (5 files) removed from the report directory.
  ```

**Use one report directory per recurring job.** `-ReportRetentionRuns`
counts every run in the directory, so two jobs sharing one directory would
remove each other's reports. A maximum age shorter than a running import's
duration can remove that import's journal; on Windows the open file fails to
delete with a warning.

## Aborted runs and the journal

If a run fails after it has started reading (for example the connection is
lost during the write stage), it still writes its report with run status
`Aborted`, the reason (`abortReason`), the outcomes so far, and the records
not processed. Then the error is raised as usual.

During a real import, `<runId>.journal.jsonl` records every write outcome as
soon as it is known, so even a hard crash (killed process, power loss) cannot
lose the IDs of items already created. The journal is deleted after the
final report is written. If a run dies before that, the **next run** that
uses the same report directory renders an `Aborted` report from the journal
(with a warning) and deletes the journal. Journals of imports that are still
running are left alone.

## Logging

All console output uses the standard PowerShell streams, so the usual means
redirect or suppress it:

| Stream | Content |
|---|---|
| Information | stage summaries, the dry-run issues, the report summary and paths (`-InformationAction SilentlyContinue` hides them) |
| Verbose | detail, e.g. converted values with the values opt-in (`-Verbose`) |
| Warning | e.g. `Unknown` outcomes, writing stopped by `continueOnError` |
| Error | the error that stopped the run |

The report files are the persistent record of a run; there is no separate
log file. Redirect the streams (`*> run.log`) if you need one.
