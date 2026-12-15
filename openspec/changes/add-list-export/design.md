# Design

## Context

See proposal.md for the motivation. The import side already has every
building block the export needs, in the reverse direction:

- `Connect-ImportTarget` and `Resolve-ImportTargetList`
  (`src/SharePoint/Connection.ps1`) connect and find a list from an options
  object with the `connection` section.
- `Get-ImportTargetSchema` (`src/SharePoint/SchemaDiscovery.ps1`) reads the
  fields into descriptors (`Type`, `Writable`, `Supported`, `DateOnly`,
  `RichText`, `AllowMultipleValues`, `TermSetId`, `LookupField`, ...) and the
  site time zone. It also checks the add/edit permission of the import's
  write mode, which an export does not need.
- `Read-ImportTermSetTree` (`src/Converters/TaxonomyResolver.ps1`) reads a
  term set's tree by ID, the way that works on every tenant.
- `ConvertTo-ImportCsvText`, `Write-ImportFileText` and the XLSX report
  writer (`src/Reporting/`) write CSV (UTF-8 with BOM) and XLSX files with
  ImportExcel.
- `ConvertTo-ImportInvariantText` (`src/Converters/ValueConversion.ps1`)
  renders numbers, booleans and dates culture-independently. It is the
  inverse of what the converters parse.

The value forms the importer accepts are documented in `docs/conversion.md`
and `docs/resolvers.md`. The export writes exactly those.

## Goals / Non-Goals

**Goals:**

- One read-only command whose file the importer reads back unchanged with
  default options, for the field types the importer supports.
- Reuse the import's connection, schema and term reading, not a second
  implementation.

**Non-Goals:**

- Sharing the import pipeline (`Invoke-ImportRun`). The export has no
  mapping, validation, dry run or report. It is a separate, short pipeline.
- Streaming output for lists that do not fit into memory.

## Decisions

### D1: A separate command with its own short pipeline

`Export-SPListData` runs four steps in `src/Export/`:

1. **Check:** the format, the target file and `-Force`, before connecting.
2. **Connect and read the schema:** reuses `Connect-ImportTarget` and
   `Get-ImportTargetSchema` with a write-mode-free permission check (D2).
3. **Read items:** page by page (D5).
4. **Format and write:** every value, then the file (D6-D10).

Parameters: `-SiteUrl`, `-List`, `-Path`, `-Format` (`csv`, `xlsx`, `json`),
`-Fields`, `-View`, `-MultiValueDelimiter`, `-Force`, and the connection
parameters of `Import-SPListData`, which are copied with the same validation
and help. The command builds an options object with the same `siteUrl`,
`listName` and `connection` sections, so the connection code is reused
unchanged.

Alternative considered: `Import-SPListData -Direction Export`. Rejected,
because almost no parameter would mean the same in both directions, and the
import's safety defaults (dry run, `-Execute`) make no sense for a read.

### D2: Permission check by purpose

`Get-ImportTargetSchema` gets a parameter for the permission check: the
import passes its write mode as today, and the export asks only for
`ViewListItems`. A missing view permission is `SPListImport.ListAccessDenied`,
as when the list cannot be read today.

### D3: Fields

The default set is the descriptors with `Writable` and `Supported`, in the
schema's field order: the importer's own target fields. `-Fields` names are
looked up by internal name first, then display name (case-insensitive), like
the mapping. Any field of the list can be named, including read-only ones
such as `ID`, `Created` or `Modified`. A field type without a formatter
(D7) is written as its text form, with the warning `export-type-as-text`
once per field.

### D4: Headers

Display name by default, because the importer maps a display name to its
field, and a person editing the file recognizes it. The internal name is
used when the display name is ambiguous: another exported field has the same
display name, or the display name equals the internal name of any field of
the list. The importer matches internal names first, so such a display
name would map to the wrong field.

### D5: Reading items

- Without `-View`: `Get-PnPListItem -List <id> -Fields <internal names>
  -PageSize 2000`. It pages by ID, so it works above the list view
  threshold.
- With `-View`: `Get-PnPView -List <id> -Identity <name>` gives
  `ViewQuery` and `ViewFields`. The items come from `Get-PnPListItem -Query`
  with `<View Scope='RecursiveAll'><Query>{ViewQuery}</Query><ViewFields>…</ViewFields><RowLimit Paged='TRUE'>2000</RowLimit></View>`
  and `-PageSize 2000`. The view's fields are mapped to descriptors by
  internal name. View fields that are not list fields, such as
  `LinkTitle` or `DocIcon`, are mapped to their base field (`LinkTitle` →
  `Title`) or skipped.
- Folder items (`FSObjType` = 1) are skipped in both cases.

A view whose filter uses an unindexed column on a list above the threshold
fails in SharePoint. That error is reported as it comes, with a hint to use
an indexed column or no view.

### D6: A formatter registry, the inverse of the converter registry

Formatters are registered by `TypeAsString` in `src/Export/ValueFormatters.ps1`
(`Register-ExportValueFormatter -Type -Formatter`), like
`Register-ImportValueConverter`. A formatter gets the raw `FieldValues` value,
the descriptor and the export settings. It returns the value: a scalar, or a
list for a multi-value field. It also returns warnings. The file writer
joins lists for CSV/XLSX and keeps them as arrays for JSON. A new field type
needs one converter and one formatter.

| Type | Raw value (CSOM) | Written |
|---|---|---|
| Text, Note, Choice | string | as is (rich Note: D9) |
| MultiChoice | string[] | list |
| Number, Currency | double | decimal, invariant |
| Integer, Counter | int | invariant |
| Boolean | bool | `true` / `false` |
| DateTime | DateTime (UTC) | D8 |
| URL | FieldUrlValue | `Url, Description`, or `Url` when equal or empty |
| User, UserMulti | FieldUserValue(s) | D7 |
| Lookup, LookupMulti | FieldLookupValue(s) | `LookupValue` |
| TaxonomyFieldType(Multi) | TaxonomyFieldValue(Collection) | D7 |

### D7: People and terms

- **People:** `FieldUserValue.Email` when set. Otherwise the principal with
  the `LookupId` from one `Get-PnPUser` call per run, with its `LoginName`.
  If no site user has that ID, the site groups from one `Get-PnPGroup` call
  are checked, and a group is written by its `Title`. If neither matches, the
  display name (`LookupValue`) is written with the warning
  `export-person-unresolved`. The importer accepts display names only with
  `resolveUserDisplayNames`, so the warning says so.
- **Terms:** one `Read-ImportTermSetTree` per term set, which gives a
  GUID → path index built from the default labels. Then
  `TaxonomyFieldValue.TermGuid` → `Europe > Germany > Berlin`. A GUID that
  is not in the tree is written as the GUID with `export-term-not-found`.
  The importer accepts the full path because a path may start at any level,
  and a full path is never ambiguous.

### D8: Dates

The raw value is UTC. It is converted to the site time zone from the schema.
Date-only fields are written as `yyyy-MM-dd`. Date-times are written as
`yyyy-MM-ddTHH:mm:ss`. If that local time occurs twice (the fall
daylight-saving change), the offset is appended (`+02:00` or `+01:00`). The
importer would otherwise take the earlier instant, which is wrong for the
later one.

### D9: Rich text

A rich-text Note is flattened. `<br>`, `</p>` and `</div>` become line
breaks, other tags are removed, character references are decoded with
`WebUtility.HtmlDecode`, and repeated blank lines are collapsed. The
importer HTML-encodes rich text on import, so writing the HTML would show
the markup literally after a round trip. The warning
`export-rich-text-flattened` (once per field) states that formatting is lost.

### D10: Writing the file

All rows are formatted in memory first. The file is then written to a
temporary file `<name>.<random>.tmp` in the target directory and moved to
the target with `File.Move(..., overwrite: -Force)`. This way a failed read
or format leaves no partial file, and an existing file is never truncated.

- **CSV:** `ConvertTo-ImportCsvText`, UTF-8 with BOM.
- **XLSX:** ImportExcel, worksheet `Items`, with typed cells. Number and
  boolean values are written as such. Dates are written as text in the D8
  form, because a date cell has no time zone and the importer reads date
  cells as they are. Every other cell is text. Text cells that start with
  `=` are written as text, never as formulas.
- **JSON:** `ConvertTo-Json -Depth 4` of an array of ordered objects, UTF-8
  without BOM. Numbers and booleans are written as JSON values, lists as
  arrays, empty values as `null`.

### D11: Result and logging

The command returns `SPListImport.ExportResult` with `Path`, `Format`,
`SiteUrl`, `List`, `View`, `Columns` (header, internal name, type),
`ItemCount` and `Warnings` (code, field, item ID and message; never a
value). Progress (`Write-Progress` per page) and an Information summary
name counts only.

## Risks / Trade-offs

- [Lookup labels that are not unique in the lookup list] → The importer
  reports `lookup-ambiguous` on re-import. This is documented. A key field
  option for the export (`lookupKeyFields`) can follow.
- [Memory: all formatted rows are held before writing] → Acceptable for the
  list sizes the importer targets (tens of thousands). The docs give the
  limit and recommend a view for very large lists.
- [Fields of other sites' lookup lists] → `LookupValue` is still the shown
  value. Re-import works if the target's lookup list has the same values.
- [Calculated and other unsupported types requested with `-Fields`] → They
  are written as text with `export-type-as-text`. The importer cannot write
  them anyway.
- [Formula injection when the CSV is opened in Excel] → Values starting
  with `=`, `+`, `-` or `@` are kept as is, because the importer must read
  them back unchanged. The docs warn about opening untrusted exports in
  Excel. XLSX cells are always typed, never formulas.
