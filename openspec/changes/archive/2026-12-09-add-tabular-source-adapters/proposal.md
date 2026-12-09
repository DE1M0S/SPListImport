# Proposal

## Why

V1 imports tabular data: Excel workbooks and delimited text exports (CSV,
and TSV as produced by Excel's "Text (Tab delimited)" export and many
database tools). These are the formats SharePoint list owners actually have.
This change implements req-de.md FR-01 on top of the `source-adapters`
contract from `add-source-adapter-architecture`.

## What Changes

- XLSX adapter: choose the worksheet, find the header row, read natively
  typed cells (text, number, boolean, date), report Excel error cells, and use
  the real worksheet row number as the locator.
- CSV adapter: quoted fields as in RFC 4180 (delimiters, line breaks and
  doubled quotes inside quotes), a configurable delimiter with comma/semicolon
  detection, a configurable encoding with strict UTF-8 by default, and the
  physical line number as the locator.
- TSV adapter: the CSV adapter with a tab delimiter. `.tsv` and `.tab`
  map to it.
- Header handling common to all three: the header row is configurable,
  defaulting to the first non-empty row. Empty headers above data are an
  error, and so are duplicate headers.
- **Extends req-de.md FR-01:** TSV is added. "Recognition of the header row"
  is specified as "first non-empty row, overridable", not as a heuristic.

Out of scope: `.xls` (BIFF), `.xlsm`/`.xlsb`, `.ods`, password-protected
workbooks, several worksheets in one import, recalculating formulas,
fixed-width text files, XML/JSON (V2/V3 changes), splitting multi-value
strings (that is converter work, FR-05).

## Capabilities

### New Capabilities

- `tabular-sources`: reading XLSX, CSV and TSV files into records of the
  `source-adapters` model, covering worksheet and header selection, delimiter
  and encoding handling, and tabular locators.

### Modified Capabilities

None. `source-adapters` is introduced by `add-source-adapter-architecture`,
and this change only builds on it.

## Impact

- Implements req-de.md FR-01 (worksheet selection, header row, empty cells,
  Excel date values, empty/invalid record detection, record count); feeds
  FR-07 (dry-run counts) and FR-09 (row numbers).
- Code: `src/Sources/XlsxSource.psm1`, `CsvSource.psm1` (also serving TSV),
  registry entries; `tests/Unit/Sources/`, `tests/Fixtures/tabular/`.
- Dependency: ImportExcel 7.8.10 (already pinned; bundles EPPlus 4.5.3.2)
  for XLSX. CSV/TSV use .NET only.
- Import-profile options (`worksheet`, `headerRow`, `delimiter`, `encoding`)
  are named here. Their JSON Schema belongs to the profile change.
- Depends on `add-source-adapter-architecture`, which must be implemented
  and archived first.
- **Safety guarantees: none affected** (read-only).
