# Design

## Context

This change builds on the `source-adapters` contract (change
`add-source-adapter-architecture`: record model D1/D2, adapter functions D3,
read issues D4). The runtime is PowerShell ≥ 7.4, and ImportExcel 7.8.10 is
pinned. It bundles EPPlus 4.5.3.2.

Findings from a probe on 2026-12-09 with the pinned versions (scratch script,
not committed):

- `Import-Excel` returns `[DateTime]` for date-formatted cells and `[double]`
  for numbers. It discards worksheet row numbers, and it turns an empty row
  between data rows into an object whose properties are all null.
- `Open-ExcelPackage` with `$ws.Cells[...]` gives `Value` typed by EPPlus,
  plus
  `Style.Numberformat.Format`, `Text` and `$ws.Dimension`.
- `Export-Excel` turns the string `"0042"` into the number 42 unless
  `-NoNumberConversion` is used (this matters for test fixtures).
- `[Microsoft.VisualBasic.FileIO.TextFieldParser]` is available in pwsh 7.6
  (assembly `Microsoft.VisualBasic.Core`).

## Goals / Non-Goals

**Goals:**

- Exact row and line numbers for every record.
- No silent data changes: leading zeros, encodings and Excel errors all
  surface.
- CSV/TSV parsing that streams line by line.

**Non-Goals:**

- Recalculating formulas (EPPlus 4.5 in ImportExcel does not expose
  `Calculate()` in PowerShell, and imports should reflect what the user saw
  in Excel anyway).
- Guessing the header row from content.

## Decisions

### D1: XLSX via the EPPlus worksheet API, not `Import-Excel`

Use `Open-ExcelPackage`, iterate `$ws.Dimension` row by row, and read `Value`
for each cell. This gives real row numbers, lets us tell empty rows apart,
and exposes `OfficeOpenXml.ExcelErrorValue` for error cells. Rejected:
`Import-Excel`, which loses row numbers (FR-09) and hides empty rows. Its
header handling (`-HeaderName`, `-StartRow`) also does not report duplicate
or empty headers.

Value mapping: `string` → string (then D5 of the architecture change for
empty → null), `double` → `[decimal]`, `bool` → bool, `ExcelErrorValue` →
read issue `read-excel-error`, a formula with no cached value → read issue
`read-formula-without-result`, anything else → read issue
`read-value-unsupported`. Numbers formatted as text in Excel are strings in
the file and stay strings. The workbook is opened on a `FileStream` with
`FileAccess.Read` and `FileShare.ReadWrite` and is never saved.

**Dates (amended 2026-12-09 during implementation).** A probe of a saved and
reopened workbook showed that EPPlus 4.5.3.2 returns date cells as `double`
(OLE automation dates), not `DateTime`. So a numeric cell is a date-time when
its number format is a date or time format: built-in format IDs 14-22, 27-36,
45-47 and 50-58, or a custom format with `d`, `y`, `h` or `s` (or a lone `m`)
outside quoted text, escapes and `[...]` sections. Elapsed-time formats
(`[h]:mm`) stay numbers. The value is converted with `DateTime.FromOADate`
(plus 1462 days for workbooks using the 1904 date system), Kind
`Unspecified`.

### D2: CSV/TSV via a small quote-aware parser on a strict `StreamReader`

**Amended 2026-12-09 during implementation.** The parser reads physical lines
from a `StreamReader` created with `UTF8Encoding($false, $true)` (throws on
invalid bytes, BOM detection on) or with the encoding the option names. It
splits each line on the delimiter outside quotes; a field that starts with a
quote may contain the delimiter, doubled quotes and line breaks (the record
then continues on the next line). Lines without any quote take a fast path
(`String.Split`). Each record carries the physical line it starts on. A quote
that is still open at the end of the file becomes the read issue
`read-unterminated-quote`.

Originally this decision chose `TextFieldParser`. It was dropped because it
skips blank lines silently: its `LineNumber` before `ReadFields()` then points
at a skipped blank line, so locators after blank lines would be wrong, and
empty rows between data rows could not be counted. Still rejected:
`Import-Csv`. It has no line numbers, fails with a generic "member already
present" message on duplicate headers, renames empty headers to `H1…`, and
replaces invalid UTF-8 with U+FFFD without saying so.

No trimming in the parser; empty and whitespace-only values become null in
the architecture's normalization.

### D3: Delimiter detection only between comma and semicolon

German-locale Excel writes `;` and English-locale Excel writes `,`. Both are
common for the target users. Detection looks only at the header line, outside
quotes. A tie with both characters present is an error, because guessing
wrong would shift every column. Tab, pipe and other delimiters need the
option, or the `.tsv` extension.

### D4: Header row = first non-empty row, explicit number overrides

This is predictable and explainable. Heuristics such as "first row where all
cells are text" fail on numeric headers like years. The option is the
1-based worksheet row or the physical line number, which is what the user
sees.

### D5: Test fixtures

CSV/TSV fixtures are committed as small text files under
`tests/Fixtures/tabular/`, including a Windows-1252 file and a file with a
BOM. Use `.gitattributes` `-text` for the encoding fixtures so git does not
touch their bytes. XLSX fixtures are **generated at test time** with
`Export-Excel -NoNumberConversion` plus direct EPPlus cell writes (for error
values and number formats) into Pester's `TestDrive:`. No binary files go
into the repo, and the fixture definitions can be reviewed in the test code.
Do not use `-AutoSize` (it needs `libgdiplus` on Linux). EPPlus 4.5 cannot
write error cells (it stores them as text), so the fixture helper
(`tests/Unit/TestHelpers/XlsxFixture.psm1`) patches them into the sheet XML as
`<c t="e"><v>#DIV/0!</v></c>`, which EPPlus then reads as `ExcelErrorValue`.

## Risks / Trade-offs

- [Workbooks written by non-Excel tools may have formulas without cached
  values] → `Value` is null, so the field is silently empty. Mitigation: if a
  cell has a formula but no cached value, give it a read issue "formula
  without cached result; open and save in Excel".
- [Date-time Kind `Unspecified`] → the time-zone interpretation belongs to
  the DateTime converter change and is documented there.
- [Huge `$ws.Dimension` caused by formatting far below the data, e.g. row
  1,048,576] → trailing empty rows are just skipped empty records. Reading
  stops after the last row with a value, but the stats would count them as
  empty records. Mitigation: count only empty rows *between* data rows, not
  trailing ones.
- [EPPlus 4.5.3.2 is old and LGPL-licensed, as bundled by ImportExcel] → this
  is acceptable for V1. A C# port would pick its own library (req-de.md §2.3
  mentions ClosedXML).

## Migration Plan

None. This is greenfield code.

## Open Questions

- Should `.txt` map to TSV by default (Excel's "Text (Tab delimited)" saves
  `.txt`)? For now it needs the explicit format option, and a default can be
  added later without changing the specified behavior for other extensions.
