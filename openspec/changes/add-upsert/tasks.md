# Tasks

## 1. Options and parameters

- [ ] 1.1 Add `writeMode` (`insert`/`update`/`upsert`, default `insert`) and `keyFields` (non-empty list of distinct names) to `schemas/import-profile.schema.json` for every profile version and to `src/Core/Options.ps1`, with defaults. Pester tests: the defaults are applied, an `upsert` profile loads, and `"writeMode": "sync"` and `"keyFields": []` fail with errors pointing to `/options/writeMode` and `/options/keyFields`. `build/Test-ImportProfiles.ps1` passes with a new upsert example profile in `profiles/`.
- [ ] 1.2 Add `-WriteMode` (`[ValidateSet]`) and `-KeyFields` to `Import-SPListData` through the option map (D1). Fail before connecting when `update`/`upsert` has no key fields. Warn when key fields are set in `insert`. Tests: the parameter overrides the profile, `-WriteMode merge` fails before reading the source, `update` without key fields fails before any PnP call, and the help text lists both parameters.

## 2. Matching and validation

- [ ] 2.1 Add the import-level key checks to `src/Core/ValidationStage.ps1`: every key field is mapped and is Text, Number, Integer or single-value Choice, otherwise stop before validating records and name the field. Tests with the schema mocks: an unmapped key field, a User key field and a multi-value Choice key field each stop the run with the field's name.
- [ ] 2.2 Implement matching (D2): query the first key field's distinct values through `Get-ImportListItemMatch` (ViewFields: ID, key fields, mapped fields), then compare the other key fields in memory, with text compared case-insensitively. Set `Record.Action`, `Record.ItemId` and `Record.Current` (D3). Tests with mocked `Get-PnPListItem`: a composite key matches only the right item, `p-7` matches `P-7`, 1,200 distinct keys are sent as 3 queries, and no write cmdlet is called.
- [ ] 2.3 Add the key errors `key-value-missing`, `key-duplicate-in-source` (naming the other locators), `key-ambiguous` and `key-not-found` (`update` only). In `upsert`, a record without a match becomes `Create`. Tests for each code, plus a test that `upsert` turns an unmatched record into a valid create.
- [ ] 2.4 Adjust the existing rules by action (D3). An unmapped required field does not stop `update`, and in `upsert` it is a per-record `required-value-missing` for `Create` records only. An empty required cell is valid for `Update`. `unique-exists-in-list` ignores the record's own matched item. Tests: the four new scenarios of the `record-validation` delta, and the existing `insert` tests stay green unchanged.
- [ ] 2.5 Compute the changes and `Unchanged` (D4). Take the mapped non-empty values, compare them in write form (lookup IDs, sorted multi-values, UTC instants, invariant numbers), let undecidable fields count as changed, and fill `Record.Changes`. Records with no changes get status `Unchanged`. Tests: an empty cell keeps the value, equal values in each comparison form are dropped, a rich-text field counts as changed, and a re-run against unchanged items gives all `Unchanged`.

## 3. Writing

- [ ] 3.1 Extend `Write-ImportRecordChunk` (D5). `Update` records go through `Set-PnPListItem -Identity -Values <changed only> -UpdateType Update`, in the same batch as creates and in source order. With `batchSize` 1 they go without a batch. `Unchanged` records are never written. Tests with the PnP mocks: a mixed chunk queues adds and sets in source order, the values sent are only the changed fields, `batchSize` 1 calls `Set-PnPListItem` without `-Batch`, and an `insert` run never calls `Set-PnPListItem`.
- [ ] 3.2 Extend `Resolve-ImportBatchOutcome` and the outcome setters. A 2xx answer for an update means `Updated` with the known item ID and the changed fields, an error answer means `Failed`, and misaligned details mean `Unknown`. Tests: the "mixed batch in an upsert" scenario (40 created, 59 updated, 1 failed), and an interrupted batch with updates gives `Unknown`.
- [ ] 3.3 Add the write mode and the create and update counts to the confirmation prompt and to the dry-run summary (`dry-run` "Planned writes"). Tests: the `ShouldProcess` text names mode `upsert`, 30 to create and 70 to update, and the dry-run output shows the same counts and the matched item IDs.

## 4. Reports, result and resume

- [ ] 4.1 Add `Updated` and `Unchanged` to the counts, the result object, the records CSV (new column `ChangedFields`), the JSON report (`writeMode`, `changedFields`) and the XLSX report. Raise `reportVersion` to 2 in `schemas/import-report.schema.json`. Tests: the counts add up for an upsert run, the JSON report validates against the schema, and the records CSV lists the changed field names without values.
- [ ] 4.2 Write `<runId>-updates.csv` (D6) after an executing run with at least one `Updated` record, whatever the values opt-in says, and include it in the run's report files so retention removes it. Tests: the "Updates file" scenario (`Status` `Open` → `Done`, no values in the other files), no file when nothing was updated, and retention deletes it along with the run.
- [ ] 4.3 Resume (D7): accept report versions 1 (meaning `insert`) and 2, take `writeMode` and `keyFields` into the option layer, reject a conflicting `-WriteMode` or `-KeyFields` with `ResumeOptionNotAllowed` before connecting, and skip `Created`, `Updated` and `Unchanged` records. Tests: the "upsert resumed" and "write mode on the command line" scenarios, and a version 1 report still resumes.

## 5. Integration test

- [ ] 5.1 Add an opt-in upsert test to `tests/Integration/` (`import-safety` snapshot scenario): snapshot 5 items, upsert 3 records (2 matching, 1 not), assert the 3 unmatched items are identical, the 2 matched items differ only in mapped fields with values, exactly 1 new ID exists, and a second run gives 3 `Unchanged`. Extend `Initialize-TestList.ps1` and the README if the test needs more seed items. The test is written but not run: it needs the tenant. Its unit-level counterpart is covered by 3.1.

## 6. Docs, conventions and wrap-up

- [ ] 6.1 Reword the safety convention (D8) in `AGENTS.md`, the `openspec/config.yaml` context and its proposal rule, `docs/safety.md` and the README: writes are limited to the write mode (default `insert`), with no delete and no schema change. Verify with `grep -rn "insert-only\|Insert only" AGENTS.md openspec/config.yaml docs README.md` and keep only historical mentions.
- [ ] 6.2 Document the write modes in `docs/profiles.md` (options, sample), `docs/import-execution.md` (what an update changes, empty cells, `Unchanged`, the comparison cases that always write, last writer wins), `docs/validation.md` (the key codes, indexing the key field), `docs/reports.md` (the new statuses, the updates file and its personal data) and `docs/resume.md`. Verify that the docs test in `tests/Unit` passes for every parameter named in the docs.
- [ ] 6.3 Run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass. Update `TODO.md`: remove upsert from the "Later" item and add the archive-order item and a Done entry.

## Workflow follow-up

- Archive after the user merges the implementation PR and after
  `add-import-safety-guarantees`, `add-dry-run-and-import-execution`,
  `add-record-validation`, `add-import-reporting` and `add-import-resume`
  are archived. Those changes wait for the tenant, and their capabilities
  must have main specs before this change's MODIFIED and RENAMED deltas can
  be applied.
- Run the upsert integration test from 5.1 against the test tenant before
  archiving.
