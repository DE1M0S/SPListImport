# Proposal

## Why

Excel's "Text (Tab delimited)" and "Unicode Text" exports, and many other
tools, write tab-delimited data to `.txt` files. Today a `.txt` file fails
with "unsupported format" unless the user adds `-Format tsv`. Deferred as
"Later: `.txt` → TSV as a default" in `TODO.md`.

## What Changes

- `.txt` files are read as tab-delimited text (format `tsv`) when no
  format is given.
- Guard against the common mistake of a comma- or semicolon-delimited
  `.txt` file: if a `.txt` file selected by its extension has a header line
  without a tab but with a comma or semicolon outside quotes, reading fails
  before any connection and suggests `-Format csv` or `-Delimiter`. This
  prevents a whole line from being read silently as one column.
- `-Format` and `-Delimiter` keep overriding as before.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `tabular-sources`: "Supported tabular formats" adds `.txt`; a new
  requirement covers the header-line guard for `.txt` files.

The `source-adapters` requirement "Source format selection" is unchanged:
its scenario "`export.txt` with the format option set to CSV" still holds,
because an explicit format overrides the extension. Historical source:
req-de.md §4 (supported formats, FR-01). Out of scope: delimiter sniffing
for `.txt` beyond the guard, fixed-width text, and other extensions such as
`.dat`.

## Impact

- Safety guarantees: none affected. The guard makes a wrong delimiter fail
  early instead of producing one-column records, which validation would
  otherwise reject record by record.
- Code: `src/Sources/SourceRegistry.ps1` (extension list),
  `src/Sources/CsvSource.ps1` (guard in the TSV info/read path).
- Docs: `docs/sources/tabular.md` (table and "Not supported" sentence),
  README.
- Compatibility: a `.txt` file that failed before now reads; nothing that
  worked before changes behavior.
