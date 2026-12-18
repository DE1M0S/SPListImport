# Tasks

## 1. Type discovery (offline)

- [ ] 1.1 Add `src/Discovery/TypeDiscovery.ps1` with `Get-ImportFieldProposal` (D1, D2): distinct non-empty values per source field, candidate types in spec precedence, the registered converters as the fit test (errors disqualify, warnings do not), the leading-zero/plus and number-not-date pre-checks, and the Number/DateTime/Text/Note/MultiChoice settings. Dot-source it from the module. Unit tests for every `source-type-discovery` scenario, with string values (CSV) and typed values (XLSX decimals, dates, booleans; JSON arrays), under `invariant` and `de-DE`. Verify: no PnP cmdlet is called (all PnP cmdlets mocked to throw).
- [ ] 1.2 Notes and statistics (D2): `discovery-near-miss` (best candidate above 50 %), `discovery-no-values`, `discovery-too-many-choices` with value-free messages. Unit tests: a note never contains a source value (assert against the test values), except `MultiChoice` choices in the settings.
- [ ] 1.3 Choice detection (D2a): thresholds, case-insensitive grouping, most frequent spelling, alphabetical order, fill-in allowed, `discovery-choice-guessed`; the same grouping and order for MultiChoice from lists. Unit tests for every scenario of "Choice detection", "Choice spelling and order", "Detected choices are flagged" and the changed "Multi-value fields" scenario, plus the exact boundaries (19/20 values, 20/21 distinct, 100/101 characters, average 4.9/5).
- [ ] 1.4 Measure discovery on 100 000 rows with `build/Measure-Import.ps1` (add a `-Discovery` switch) and record the time in the session log. Verify: discovery takes less time than reading the same file.

## 2. List definition

- [ ] 2.1 Add `schemas/list-definition.schema.json` (D3): version 1, list keys, `titleField`, fields with type-specific keys via `if`/`then` (`fillIn` on Choice/MultiChoice only, default `true`), `notes` allowed, unknown keys rejected, supported types only. Add `examples/projects.list.json` and validate it in `build/Invoke-Checks.ps1` (extend `build/Test-ImportProfiles.ps1` or add a sibling script). Verify: Invoke-Checks validates the example; a fixture with `Lookup` fails.
- [ ] 2.2 Factor the JsonSchema.Net validation and JSON-pointer error formatting out of `src/Core/ImportProfile.ps1` into a shared helper, and add `Read-ImportListDefinition` with the rule checks (unique display and internal names, internal name pattern). Unit tests for the "Invalid definitions stop the run" scenario and fixtures in `tests/Fixtures/`; the existing profile tests still pass unchanged.
- [ ] 2.3 Add `ConvertTo-ImportInternalName` (D7) with the transliteration from mapping assistance, PascalCase, digit prefix, 32-character limit and collision suffixes against other fields and the generic list's built-in names. Add `src/SharePoint/GenericListFields.psd1`. Unit tests for `Größe (cm)` → `GroesseCm`, `Modified` → `Modified1`, a 40-character name, two names that collide after cutting, and a name starting with a digit.
- [ ] 2.4 Build a definition from proposals: title from the source file name, title field detection with the column-mapping normalization, built-in name notes, not-creatable fields left out with their note. Unit tests for the "Title field" and "Internal names" scenarios at definition level.

## 3. New-SPListDefinition

- [ ] 3.1 Add `New-SPListDefinition` to `src/SPListImport.psm1` (D8) with the source parameters, `-Culture`, `-DateFormats`, `-Title`, `-OutFile`, `-Force`, `-NoChoiceDetection` and comment-based help with examples. Export it from the manifest; update the exported-command note in `AGENTS.md`. Unit tests for "Offline proposal" (no PnP call) and "Existing output file" (file unchanged), a written file that passes the schema of 2.1, and the scenario "Switched off".
- [ ] 3.2 Document type discovery and the definition format in the new `docs/list-creation.md` (rules, precedence, Choice detection and its thresholds, fill-in, near misses, how to edit a definition, supported types, and that the definition file holds the detected choices as source data). Verify: every example in the doc validates against the schema (copy them into a test fixture).

## 4. Planned schema and dry run

- [ ] 4.1 Add `-CreateList`, `-ListDefinition` and `-NoChoiceDetection` to `Import-SPListData` and the options object; the pre-connection checks read and validate the definition, stop on `-ListDefinition` without `-CreateList`, and on a title that differs from `-List`. Extend the `ListNotFound` message with the `-CreateList` hint. Unit tests: each check stops before `Connect-PnPOnline`; the existing `ListNotFound` test asserts the hint.
- [ ] 4.2 Add `New-ImportPlannedSchema` (D4): PnP-shaped field objects from the definition and `GenericListFields.psd1` through `ConvertTo-ImportFieldDescriptor`, `Title` display name and `Required`, `Schema.Creation`. Unit tests: each declarable type yields the descriptor a real field of that type yields (compare with the existing descriptor test fixtures); `fillIn` sets `FillInChoice`, so the dry run reports the scenarios of "Fill-in choices" as a real list would.
- [ ] 4.3 Branch in `Get-ImportTargetSchema` (D5): with `-CreateList` and `ListNotFound`, check `ManageLists` and the URL, infer or take the definition, build the planned schema. Dry run output: "list will be created" and the planned fields with type, settings and notes. Unit tests for "Planned schema in the dry run", "Permission to create lists" (dry-run warning, execute stop), "List URL", and "Existing list is never changed" (with `-CreateList` on an existing list, no `New-PnPList`/`Add-PnPField*`/`Set-PnPField` call).
- [ ] 4.4 Round-trip test: for a CSV, an XLSX and a JSON fixture with every inferable type, a dry run with `-CreateList` maps every column to its planned field and reports every record `Valid`. Verify: the test passes for both cultures of 1.1.

## 5. Creation and execution

- [ ] 5.1 Add `src/SharePoint/ListCreation.ps1` with the field XML generator per declarable type (D5 step 3). Unit tests: XML per type with internal name, display name, `Decimals`, `Format="DateOnly"`, choices (XML-escaped) with `FillInChoice` from `fillIn`, `RichText="FALSE"`, and `UserSelectionMode` for `User`/`UserMulti`.
- [ ] 5.2 Add `New-ImportTargetList` (D5, D6) and call it in `Invoke-ImportPipeline` after confirmation and before the journal; extend the confirmation text (`import-safety`). Unit tests with mocked `New-PnPList`, `Add-PnPFieldFromXml`, `Set-PnPField`, view cmdlets: call order; "No valid record" creates nothing; "List creation declined" creates nothing; "Normal creation" reads the schema back before the first `Add-PnPListItem`/batch call.
- [ ] 5.3 Read-back comparison and partial failure (D6): `ListCreationIncomplete`, outcomes per field, no item written, no delete cmdlet called, message with the ways on. Unit tests for "Renamed internal name" and "Field fails".
- [ ] 5.4 Report and result (D9): `listCreation` in `schemas/import-report.schema.json` and the report writer, `ListCreation` on the result object, for planned (dry run), created and failed. Unit tests: reports validate against the schema; no source value appears except in the definition. Update `docs/reports.md`.
- [ ] 5.5 Update `docs/safety.md` (the one schema operation and its limits), `docs/import-execution.md` (creation step, partial failure) and README ("Create the target list"). Verify: the README example commands match the parameter names (`Get-Command` check in the existing help test, if present; otherwise by hand, noted in the session log).

## 6. Integration and checks

- [ ] 6.1 Integration test `tests/Integration/ListCreation.Tests.ps1` (opt-in): snapshot the test list, run `Import-SPListData -CreateList -Execute -Confirm:$false` into a uniquely named new list from a fixture with every declarable type, assert the fields and items, assert the test list equals its snapshot, and remove the new list in `AfterAll` (test cleanup only, not the importer). Document it in `tests/Integration/README.md`. Verify: skipped without the environment variables; run on the tenant before archive.
- [ ] 6.2 Run `pwsh ./build/Invoke-Checks.ps1` (lint, unit tests, schemas, profiles, OpenSpec validate) and update `TODO.md`. Verify: all checks pass.

## Workflow follow-up

- Archive only after `add-import-safety-guarantees` and `add-upsert` are archived (the `import-safety` delta modifies their requirements).
- The user runs 6.1 on the tenant before archive.
