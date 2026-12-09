# Tasks

Prerequisites: `add-source-adapter-architecture` and
`add-sharepoint-connection-and-schema-discovery` are implemented (source field
lists and field descriptors exist). All tests use hand-built descriptors, with
no SharePoint access.

## 1. Normalization

- [x] 1.1 Implement name normalization (design D2: `_xHHHH_` decoding, diacritic removal, `ß` → `ss`, invariant lower case, letters and digits only). Verify with Pester test cases: `Project_x0020_Lead`, `Fällig am`, `Faellig am`, `due_date`, `Straße`, `Café`, `ID`, and an empty result

## 2. Automatic matching

- [x] 2.1 Implement candidate filtering (writable and supported only) and the three stages with "first stage with a candidate decides" (D1 step 2). Verify with Pester tests for each spec scenario of "Automatic matching stages"
- [x] 2.2 Implement ambiguity detection and the conflict rule (D1 step 3, D4). Verify with Pester tests for two candidates and for two sources claiming one target

## 3. Manual mapping

- [x] 3.1 Implement the merge of parameter and profile mappings, `null` as ignore, and internal-name-only targets (D3). Verify with Pester tests for override, ignore, parameter-over-profile, and display-name-as-target (error with suggestion)
- [x] 3.2 Implement the run-level errors (target not found, not writable, unsupported, duplicate target including manual + automatic). Verify with Pester tests that the result has `HasErrors` and the expected issue codes, and that no record conversion function is invoked (mock it)
- [x] 3.3 Implement the missing-source-field warning. Verify with a Pester test

## 4. Coverage and output

- [x] 4.1 Implement the coverage checks (unmapped sources, required targets with and without a default, unmapped writable targets; D5). Verify with Pester tests for each severity
- [x] 4.2 Implement the dry-run mapping table with origins. Verify with a Pester test that checks rows, the order (source order) and the origin labels
- [x] 4.3 Add a determinism test: shuffle the descriptor order and verify the mapping result and the issue order stay identical
- [x] 4.4 Document the matching rules, normalization examples and the `mapping` format (internal names, `null` = ignore) in `docs/mapping.md`. Verify that the examples match the Pester test cases

## 5. Integration check

- [x] 5.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
