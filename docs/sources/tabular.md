# Tabular sources: XLSX, CSV, TSV

Formats supported in V1. Normative behavior: the
[`tabular-sources` spec](../../openspec/specs/tabular-sources/spec.md). How adapters fit in:
[`docs/architecture/source-adapters.md`](../architecture/source-adapters.md).

| Extension | Format | Read as |
|---|---|---|
| `.xlsx` | `xlsx` | Excel workbook |
| `.csv` | `csv` | comma- or semicolon-delimited text |
| `.tsv`, `.tab` | `tsv` | tab-delimited text |

Extensions compare case-insensitively. Not supported: `.xls` (old binary
Excel), `.xlsm`/`.xlsb`, `.ods`, and `.txt` without `-Format`. Save such files
as `.xlsx` or `.csv`, or pass `-Format csv`/`-Format tsv` for text files.

## Options

Each option can be set on the command line or in the profile's `source`
section; the command line wins.

| Parameter | Profile key | Applies to | Default |
|---|---|---|---|
| `-Format` | `source.format` | all | from the extension |
| `-Worksheet` | `source.worksheet` | XLSX | the first worksheet |
| `-HeaderRow` | `source.headerRow` | all | the first row with a non-empty cell |
| `-Delimiter` | `source.delimiter` | CSV/TSV | CSV: `,` or `;` detected from the header line; TSV: tab |
| `-Encoding` | `source.encoding` | CSV/TSV | byte-order mark, else strict UTF-8 |

Examples:

```powershell
# Second worksheet "Data", header in row 3 below a title row
Import-SPListData -Path ./projects.xlsx -Worksheet Data -HeaderRow 3 -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects

# A .txt export from Excel ("Text (Tab delimited)")
Import-SPListData -Path ./export.txt -Format tsv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects

# A legacy CSV saved as Windows-1252, semicolon-delimited
Import-SPListData -Path ./kontakte.csv -Encoding windows-1252 -Delimiter ';' -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Contacts
```

`-Delimiter` takes one character, or `tab`.

## How values are read

- **XLSX:** text cells become strings, numbers become decimals, `TRUE`/`FALSE`
  become booleans, and cells with a date or time number format become
  date-times (never serial numbers). A formula delivers its stored result.
  Error cells (`#N/A`, `#DIV/0!`, ...) and formulas without a stored result
  give the record a read issue, so it is reported as invalid and not written.
- **CSV/TSV:** every value is a string, exactly as in the file: `0042` stays
  `0042`. Numbers, dates and booleans are interpreted later by the converter
  of the target field, using `-Culture`.
- Empty and whitespace-only values are empty (null). Surrounding spaces of
  other values are kept.

## Header and rows

- Rows above the header row are ignored. Header names are trimmed. Two
  headers that differ only in case or surrounding spaces (`Title`, `title `)
  stop the read with an error naming both and their positions.
- A column without a header is ignored when it is empty. If it holds a value,
  the read stops and names the column (`D` in XLSX, the column number in
  CSV/TSV).
- Completely empty rows between data rows are counted as empty records and
  skipped. Empty or merely formatted rows after the last data row are not
  counted.
- CSV/TSV: a row with fewer values than headers gets empty values for the
  missing fields. A row with more values gets the read issue
  `read-extra-values` ("Expected 3 values but found 4.").

## Where records are reported

Every record is located the way you find it in the file:

- XLSX: `projects.xlsx, worksheet Import, row 17` (the row number Excel shows)
- CSV/TSV: `contacts.csv, line 6` (the physical line where the record starts,
  also after multi-line quoted values)

## Errors that stop the read

| ErrorId | Cause |
|---|---|
| `SPListImport.UnsupportedFormat` | unknown extension or format; the message lists the supported formats |
| `SPListImport.WorksheetNotFound` | the named worksheet does not exist; the message lists the worksheets |
| `SPListImport.HeaderNotFound` | no non-empty row, or the given header row is empty or missing |
| `SPListImport.DuplicateFieldName` | two headers with the same name |
| `SPListImport.DataUnderEmptyHeader` | a value in a column without a header |
| `SPListImport.DelimiterAmbiguous` | the CSV header line contains both `,` and `;`; set `-Delimiter` |
| `SPListImport.SourceEncodingInvalid` | the file is not valid UTF-8; set `-Encoding` (for example `windows-1252`) |
| `SPListImport.EncodingNotSupported` | unknown `-Encoding` name |
| `SPListImport.SourceUnreadable` | the `.xlsx` file is not a valid workbook |

The source file is opened read-only and is never changed or locked against
other readers.
