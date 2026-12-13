# Design

## Context

Today every stage after mapping assumes the run creates items.

- **Validation** (`src/Core/ValidationStage.ps1`) already reads the target
  list, and does so in two places: for unique checks and for
  `duplicateCheckFields`. `Get-ImportListItemMatch` sends CAML `<In>`
  queries in batches of 500 values, with `ViewFields` limited to `ID` and
  the fields it needs. `ConvertTo-ImportComparisonKey` builds comparable
  keys from converted values.
- **Write** (`src/SharePoint/WriteStage.ps1`) sends chunks of `batchSize`.
  For `batchSize` 1 it calls `Add-PnPListItem` without a batch. Otherwise it
  uses `New-PnPBatch` + `Add-PnPListItem -Batch` + `Invoke-PnPBatch
  -Details`, and `Resolve-ImportBatchOutcome` maps the details back to the
  records in queue order.
- PnP.PowerShell 3.5.0 has `Set-PnPListItem -List -Identity -Values -Batch
  -UpdateType {Update|SystemUpdate|UpdateOverwriteVersion}` (checked
  locally). So updates can go into the same batch as creates.
- **Options:** `src/Core/Options.ps1` maps each `Import-SPListData`
  parameter to a profile path. Command-line values override the profile.
- **Resume** (`src/Core/Resume.ps1`) reads a previous report, takes its
  options as a layer, and selects the records to process.
- **Reports** write `reportVersion` 1. The record status enum in
  `schemas/import-report.schema.json` is closed.
- The change touches five capabilities whose specs are still deltas of
  unarchived changes, because those changes wait for the test tenant. The
  code for all of them is already on `main`.

## Goals / Non-Goals

**Goals:**

- `update` and `upsert` work with the same pipeline, the same dry run and
  the same safety rules as `insert`. Nothing changes for an `insert` run.
- Every write decision is made during validation. The dry run predicts the
  executing run exactly, including `Unchanged`.
- Each update is traceable: the item ID, the changed fields, and the old
  and new values in the updates file.

**Non-Goals:** see the proposal's out-of-scope list: delete or sync, ID
matching, clearing values, complex key types, concurrency control and
automatic rollback.

## Decisions

### D1: The write mode is an option, not a separate command

- `writeMode` and `keyFields` join `options`, in every profile version.
  They get the parameters `-WriteMode` and `-KeyFields`, through the
  existing option map, so precedence and the report's effective options
  work unchanged.
- There is no extra switch such as `-AllowUpdate`. The user decided the
  profile is enough, because the confirmation prompt and the dry run show
  the counts.
- Rejected: a separate `Update-SPListData` command. It would duplicate the
  parameter set, and `upsert` would belong to neither command.
- `-WriteMode` is a `[ValidateSet]` parameter, so a bad value fails before
  reading the source.
- A missing `keyFields` for `update` or `upsert` is checked during option
  resolution, before connecting. A missing mapping or a bad field type is
  checked in the validation stage's import-level checks, next to
  `duplicateCheckFields`. Those checks need the schema and the mapping.

### D2: Matching is part of validation

- After conversion, validation collects the distinct non-empty values of
  the **first** key field and queries them with `Get-ImportListItemMatch`.
  The `ViewFields` are `ID`, all key fields and all mapped fields.
- The other key fields are compared in memory with
  `ConvertTo-ImportComparisonKey`. This is one query per 500 values, not
  one per record.
- Text keys are compared case-insensitively. That matches what CAML `Eq`
  and `In` return on SharePoint text fields, so the in-memory comparison
  never disagrees with the server.
- Choice keys compare the choice text. Number and Integer keys compare
  invariant numbers.
- The query has the same size limits as the unique checks. Above the
  list-view threshold (5,000 items), the first key field must be indexed.
  Otherwise the run fails with the same error the unique checks give.
  `docs/validation.md` recommends indexing the key fields.
- Rejected: one query per record. A 10,000-row upsert would mean 10,000
  round trips.
- Rejected: reading the whole list. That breaks down on large lists and
  reads far more data than needed.

### D3: The record carries the planned action

Validation sets `Record.Action` to `Create`, `Update` or `None`, sets
`Record.ItemId` for matched records, and stores the matched item's current
values of the mapped fields (`Record.Current`).

- In `insert`, every valid record is `Create`, as today.
- In `update`, a record without a match is `Invalid` (`key-not-found`).
- In `upsert`, a record without a match is `Create`.
- Each record keeps exactly one action, so per-record checks can branch on
  it:
  - `required-value-missing` is skipped for `Update`.
  - An unmapped required field is a per-record error for `Create` only.
  - `unique-exists-in-list` ignores the record's own matched item.

The record's status stays `Valid`, `Invalid` or `Unchanged`. The action is
an additional property that the dry-run output and the report read.

### D4: What changes, and `Unchanged`

- For an `Update` record, the values to write are the mapped fields whose
  converted value is not empty. Empty values keep the item's value
  (decision: empty means "no value given").
- Each such value is compared with `Record.Current` through
  `ConvertTo-ImportComparisonKey`. The comparison works on the write form:
  - lookup IDs for Lookup and User fields;
  - sorted ID or term lists for multi-value fields;
  - UTC instants for DateTime fields;
  - invariant numbers.
- Equal values are dropped. If nothing is left, the record becomes
  `Unchanged` and is not written.
- A field the comparison cannot decide counts as changed (the spec's
  "cannot be decided reliably"). Examples are a taxonomy value whose label
  differs only in its stored form, and rich text. The worst case is then
  an extra write, never a skipped one.
- `Record.Changes` holds `{Field, Old, New}` for the updates file and the
  report.

### D5: Writing

- `Write-ImportRecordChunk` queues each record by its action. `Create`
  records go through `Add-PnPListItem -Batch`. `Update` records go through
  `Set-PnPListItem -Identity <ItemId> -Values <changed values> -UpdateType
  Update -Batch`.
- Both go into the same batch, in source order, so chunking,
  `continueOnError` and the journal stay unchanged.
- `Update` (not `SystemUpdate`) keeps the editor, the modified time and
  version history honest. The user asked for changes to be traceable.
- `Resolve-ImportBatchOutcome` maps the details back in queue order:
  - a 2xx answer means `Created` (ID from the response, as today) or
    `Updated` (ID already known);
  - an error answer means `Failed`;
  - details that do not line up mean `Unknown`, as today.
- With `batchSize` 1, `Set-PnPListItem` is called without a batch.
- An update has no item-ID question, so the open spike only affects
  creates.

### D6: Statuses, reports and `reportVersion` 2

- The new statuses `Updated` and `Unchanged` appear in:
  - the counts;
  - the result object;
  - the records CSV, which gets a new column `ChangedFields` (names only);
  - the JSON report, which gets `writeMode` in the options and the counts,
    and `changedFields` per record.
- The report schema's closed status enum changes, so `reportVersion`
  becomes 2.
- `Read-ImportResumeReport` accepts versions 1 and 2. A version 1 report
  means `insert`.
- The **updates file** `<runId>.updates.csv` has the columns `RunId`,
  `Locator`, `ItemId`, `Field`, `OldValue` and `NewValue`.
  - Values are in the invariant display form: lookup and user values as
    ID and label, multi-values joined with `;`.
  - Like the failed-records file, it holds values whatever the values
    opt-in says. That is the only way the user can undo an update by hand,
    which is what they chose.
  - It belongs to the run's report files, so report retention removes it
    with the run.
- `docs/reports.md` states that the file can contain personal data.

### D7: Resume

- The previous report's `writeMode` and `keyFields` are part of the resume
  option layer, like the other options.
- A conflicting `-WriteMode` or `-KeyFields` on the command line stops the
  run before connecting. This is the same rule as for other options that
  must not change.
- The records selected skip `Created`, `Updated` and `Unchanged`.
- `Unknown` updates keep the `-IncludeUnknown` rule, even though repeating
  an update is harmless. One rule for all `Unknown` records is easier to
  explain than a special case.

### D8: Convention text

- `import-safety` "Insert only" is renamed and rewritten (RENAMED +
  MODIFIED).
- AGENTS.md, the `openspec/config.yaml` context and its proposal rule
  ("State the impact on the V1 safety guarantees (insert-only, …)") are
  reworded to "writes limited to the write mode (default insert), no
  delete, no schema change".
- These are hand-authored files, so the edit is part of this change's
  tasks.

## Risks / Trade-offs

- **[Accidental mass update]** A wrong key field can update many items.
  → Mitigations:
  - the dry run is the default and shows the per-action counts;
  - the confirmation names the update count;
  - `key-ambiguous` stops any record that matches more than one item;
  - the updates file allows undoing the changes by hand.
- **[Last writer wins]** Edits made between validation and the write are
  overwritten, and the updates file then shows the value read during
  validation. → This is documented. ETag checks are a possible later change.
- **[Comparison false positives]** Where D4 cannot decide, it writes. Such
  items get a new version even though nothing changed. → This is the safe
  direction. The cases are listed in `docs/import-execution.md`.
- **[Unindexed key on a large list]** The query fails above 5,000 items.
  → The error tells the user to index the key field. This is the same
  behavior as the unique checks.
- **[Archive order]** Six delta specs modify capabilities that do not exist
  as main specs yet. → `tasks.md` and `TODO.md` record the archive order.
  `openspec validate` already flags it as INFO.
- **[Personal data in the updates file]** Old values can be personal data.
  → It is a required output for traceability (user decision). The file is
  covered by report retention and documented.
