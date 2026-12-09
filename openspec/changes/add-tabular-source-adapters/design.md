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
- `Open-ExcelPackage` with `$ws.Cells[...]` gives `Value` typed by EPPlus
  (dates come back as `DateTime` based on the number format), plus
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
empty → null), `double` → `[decimal]`, `bool` → bool, `DateTime` → date-time
(Kind `Unspecified`), `ExcelErrorValue` → read issue, anything else → read
issue "unsupported cell value type". Numbers formatted as text in Excel are
strings in the file and stay strings.

### D2: CSV/TSV via `TextFieldParser` on a strict `StreamReader`

`TextFieldParser` handles quotes and multi-line fields and exposes
`LineNumber`, so the start line of each record can be recorded before
`ReadFields()`. The parser gets a `StreamReader` created with
`UTF8Encoding($false, $true)` (throws on invalid bytes) or the
encoding the option names, and BOM detection is on. Rejected:
`Import-Csv`. It has no line numbers, fails with a generic "member already
present" message on duplicate headers, renames empty headers to `H1…`, and
replaces invalid UTF-8 with U+FFFD without saying so. A hand-written parser
was also rejected, because `TextFieldParser` is part of .NET and well tested.

`HasFieldsEnclosedInQuotes = $true` and `TrimWhiteSpace = $false` (trimming is
done uniformly by the architecture's normalization).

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
Do not use `-AutoSize` (it needs `libgdiplus` on Linux).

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
