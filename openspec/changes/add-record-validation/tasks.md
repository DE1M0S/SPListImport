# Tasks

Prerequisites: `add-source-adapter-architecture`, `add-value-converters` and
`add-field-resolvers` are implemented. `schema-discovery` and
`column-mapping` results are faked in unit tests until those changes exist.

## 1. Engine skeleton

- [ ] 1.1 Implement `src/Core/ValidationEngine.psm1` with the pipeline order of design D1 (import-level checks → per-record pass → cross-record checks → status), collecting all issues. Verify with Pester tests: a record with two problems reports both; warnings only → `Valid`; empty records stay `Empty`; read issues → `Invalid`

## 2. Import-level checks

- [ ] 2.1 Implement the writable-field check and the required-fields-mapped check (D6, with default values). Verify with Pester tests for a mapped calculated field, an unmapped required field without a default (stop), and with a default (no stop)

## 3. Record checks

- [ ] 3.1 Implement required values (with the default-value exception), Text maximum length, Choice fill-in length, and the Number/Integer/Currency range. Verify with Pester tests for `required-value-missing`, `text-too-long` (50 vs. 60), and `number-out-of-range`

## 4. Cross-record checks

- [ ] 4.1 Implement unique values within the source on converted values (D2, D4). Verify with Pester tests: rows 4 and 9 both invalid and naming each other; `in progress`/`In Progress` treated as equal
- [ ] 4.2 Implement unique values against the list with batched CAML `<In>` queries (D3), with `Get-PnPListItem` mocked. Verify with Pester tests for `unique-exists-in-list` and the batch size of 500
- [ ] 4.3 Implement opt-in duplicate detection with `duplicateCheckFields` (D5, the non-indexed skip warning). Verify with Pester tests: option set → `possible-duplicate` warnings; option unset → no query and no warning
- [ ] 4.4 Add an integration test against the test list (unique field plus an existing item). Verify that the dry run reports `unique-exists-in-list` and the list items' `Modified` values are unchanged (opt-in run)

## 5. Documentation

- [ ] 5.1 Document the validation order, all record and import-level issue codes, and `duplicateCheckFields` in `docs/validation.md`. Verify every documented code is covered by a test

## 6. Integration check

- [ ] 6.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary, and note that `duplicateCheckFields` must exist in the profile schema)
