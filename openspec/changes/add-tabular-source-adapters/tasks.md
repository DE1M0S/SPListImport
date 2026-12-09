# Tasks

Prerequisite: `add-source-adapter-architecture` is implemented (its record
model and registry exist).

## 1. Shared header handling

- [x] 1.1 Implement header-row resolution (first non-empty row, explicit override) and empty-header/duplicate-header checks, shared by all tabular adapters. Verify with Pester tests for leading empty rows, an explicit header row, data under an empty header, and duplicates

## 2. CSV/TSV adapter

- [x] 2.1 Add CSV/TSV fixtures under `tests/Fixtures/tabular/` (comma, semicolon, tab, quoted multi-line, BOM UTF-8, UTF-16 with BOM, Windows-1252, ambiguous header, extra/missing values) and mark the encoding fixtures `-text` in `.gitattributes`. Verify that `git diff --check` passes and `file` reports the intended encodings
- [x] 2.2 Implement `CsvSource.psm1` with `TextFieldParser` on a strict `StreamReader` (design D2) and record start-line locators. Verify with Pester tests: multi-line field, doubled quotes, locator after a multi-line record, `0042` stays a string
- [x] 2.3 Implement delimiter selection (option, tab for TSV, comma/semicolon detection, ambiguity error; design D3). Verify with Pester tests for each fixture
- [x] 2.4 Implement encoding handling (option, BOM, strict UTF-8 failure that suggests the option). Verify with Pester tests for the Windows-1252 fixture with and without the option
- [x] 2.5 Implement the field-count rules (missing → null, extra → read issue). Verify with Pester tests
- [x] 2.6 Register `.csv`, `.tsv` and `.tab` in the source registry. Verify with a Pester test that each extension resolves to the right adapter and delimiter

## 3. XLSX adapter

- [x] 3.1 Write a Pester helper that generates XLSX fixtures in `TestDrive:` (`Export-Excel -NoNumberConversion` plus EPPlus cell writes for dates, booleans, error values, a formula without a cached value, and title rows). Verify that the generated file reopens with the expected cell types
- [x] 3.2 Implement `XlsxSource.psm1` with worksheet selection (named or first, an error listing the sheets) via `Open-ExcelPackage`, opened read-only. Verify with Pester tests and a test that the file's hash and timestamp are unchanged after reading
- [x] 3.3 Implement cell value mapping (design D1: text, number → decimal, bool, date, error → read issue, formula without cache → read issue) and worksheet-row locators. Verify with Pester tests for each cell kind and for the locator of row 17
- [x] 3.4 Count only empty rows between data rows, not trailing formatted rows. Verify with a Pester test on a sheet formatted down to row 5000 with data in rows 1-10
- [x] 3.5 Register `.xlsx` in the source registry. Verify with a Pester test

## 4. Documentation

- [x] 4.1 Document the tabular source options (`worksheet`, `headerRow`, `delimiter`, `encoding`, format override) and the unsupported formats in `docs/sources/tabular.md`. Verify the examples match the tested behavior

## 5. Integration check

- [x] 5.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)

## Workflow follow-up

- Archive after `add-source-adapter-architecture` has been archived.
