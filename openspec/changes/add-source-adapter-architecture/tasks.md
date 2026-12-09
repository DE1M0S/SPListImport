# Tasks

## 1. Scaffolding

- [x] 1.1 Create `src/Sources/` and `tests/Unit/Sources/` and verify that `build/Invoke-Checks.ps1` still passes with the empty modules imported

## 2. Record model

- [x] 2.1 Implement record construction helpers (locator, ordered fields, issues) per design D2 and verify with Pester tests that a record round-trips its fields in order
- [x] 2.2 Implement value normalization to the neutral kinds (D1): empty/whitespace → null (D5), numeric → `[decimal]`, out-of-range → read issue. Verify with Pester tests for each kind, including `0042` staying a string and a double of `0.1` becoming `0.1d`
- [x] 2.3 Implement the case-insensitive duplicate field-name check (D6) and verify with a Pester test that the error names both duplicates and their positions
- [x] 2.4 Implement the empty-record check and read statistics (read / empty / with issues / candidates) and verify with a Pester test that 10 rows, 1 empty and 1 with an issue give 10/1/1/8

## 3. Registry and format selection

- [x] 3.1 Implement `SourceRegistry.psm1` (format → adapter, extension → format, explicit override) and verify with Pester tests: case-insensitive extension, override wins, unknown format errors list the supported formats
- [x] 3.2 Add a test-only fake adapter registered through the registry and verify that the engine-facing registry functions work without any change to registry code (extensibility, req-de.md §10.7)
- [x] 3.3 Verify with a Pester test that format selection fails before any PnP cmdlet is called (mock `Connect-PnPOnline` and assert it is not invoked)

## 4. Documentation

- [x] 4.1 Document the adapter contract (functions, record shape, issue semantics) in `docs/architecture/source-adapters.md` and update the structure section in `AGENTS.md` (`src/Sources/` replaces `src/Readers/`). Verify the links resolve

## 5. Integration check

- [x] 5.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)

## Workflow follow-up

- Archive the change (`/openspec-archive-change`) before `add-tabular-source-adapters` is archived, so the `source-adapters` spec exists first.
