# Tasks

Prerequisites: `add-source-adapter-architecture` is archived, and the V1
multi-value converters accept list values. Re-check this task list against the then-current
specs before starting (it was written in 2026-12, before V1 was implemented).

## 1. Reader

- [x] 1.1 Add JSON fixtures under `tests/Fixtures/json/` (top-level array, wrapper with record path, root object without path, scalars of each kind, date-like strings, `12.50`, a number beyond the decimal range, arrays of scalars, an empty array, a nested owner, a non-object element, duplicate keys, a trailing comma). Verify each fixture is valid or invalid as intended
- [x] 1.2 Implement document loading with strict `JsonDocumentOptions` and disposal (design D1). Verify with Pester tests: the invalid fixture fails with a position, and the same file can be read twice in one session

## 2. Record selection and values

- [x] 2.1 Implement default record selection and the dot-separated record path (D3). Verify with Pester tests for a top-level array, a wrapper path, a root object without a path, and a path that leads to a non-array
- [x] 2.2 Implement scalar mapping (string, exact decimal via the raw text, bool, null, overflow → read issue) and scalar arrays → lists. Verify with Pester tests, including that the date-like string stays a string and `12.50` keeps its scale
- [x] 2.3 Implement the non-object element read issue, duplicate-key detection (D2), and nested-content skipping with summary counts. Verify with Pester tests for each fixture
- [x] 2.4 Implement `Get-JsonSourceInfo` (field union in order of first occurrence) and JSON-path locators (D4). Verify with Pester tests for the optional property and `$.export.projects[4]`

## 3. Registration and documentation

- [x] 3.1 Register `.json` in the source registry. Verify with a Pester test
- [x] 3.2 Add an end-to-end dry-run test with mocked SharePoint fields. Verify that a JSON record with list values and the equivalent CSV record (`"Red;Blue"`) convert to identical values (source-independent conversion)
- [x] 3.3 Document the JSON options, value mapping and limits (memory, no NDJSON) in `docs/sources/json.md`. Verify the examples match the fixtures

## 4. Integration check

- [x] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
