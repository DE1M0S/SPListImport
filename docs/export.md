# Exporting a list

`Export-SPListData` reads the items of an existing SharePoint Online list
and writes them to a CSV, XLSX or JSON file. Each value is written in a form
that `Import-SPListData` reads back to the same value with its default
options. You can export a list, edit the file in Excel and import it again,
or carry the items to another list with the same fields.

The export never changes anything in SharePoint. It uses only read cmdlets.

```powershell
Export-SPListData -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects `
    -Path ./projects.csv -ClientId <client ID>
```

## Parameters

| Parameter | Meaning |
|---|---|
| `-SiteUrl` | Absolute https URL of the site. Not with `-Connection`. |
| `-Connection` | An existing PnP connection (`Connect-PnPOnline -ReturnConnection`). |
| `-List` | Title, server-relative URL or ID of the list. |
| `-Path` | The export file. Its directory must exist. |
| `-Format` | `csv`, `xlsx` or `json`. Default: from the extension (`.csv`, `.xlsx`, `.json`). |
| `-Fields` | The fields to export, by internal or display name, in this order. |
| `-View` | Title or ID of a list view: its items, sort order and columns. |
| `-MultiValueDelimiter` | CSV and XLSX: the delimiter between the items of a multi-value field. Default: `;`. |
| `-Force` | Replace an existing file. |
| `-ClientId`, `-Tenant`, `-CertificatePath`, `-CertificateThumbprint`, `-CertificatePassword`, `-DeviceLogin` | Sign-in, as for the import ([sharepoint-connection.md](sharepoint-connection.md)). |

The command checks these before it connects:

- the format (an unknown extension without `-Format` stops the command);
- the target file (it must not exist unless `-Force` is given);
- the site URL (SharePoint Online only).

The signed-in identity needs permission to view the list's items. It needs
no permission to add or edit items.

## Columns

By default the file has a column for every field the importer can write, in
the list's field order. These are the fields that are not read-only, hidden
or system fields and whose type has a converter (see the dry-run field
overview of an import).

`-Fields` names exactly the fields to export, in this order. A name is
looked up as an internal name first, then as a display name
(case-insensitive). Any field of the list can be named, including read-only
fields such as `ID`, `Created` or `Modified`. An unknown name stops the
command before any item is read. The importer cannot write read-only
fields, so on re-import their columns are reported as unmapped or as
mapped to a read-only field.

Each column is headed by the field's display name. The export uses the
internal name instead in two cases:

- another exported field has the same display name;
- the display name is the internal name of another field of the list.

The importer matches internal names first, so such a display name would
map the column to the wrong field.

## Items

Without `-View`, the export has all items of the list, ordered by ID. With
`-View`, it has the items the view shows, in the view's sort order. It also
uses the view's columns unless `-Fields` is given. A column such as
`LinkTitle` counts as its base field (`Title`). Columns that are not list
fields, such as `DocIcon`, are skipped. Folders are never exported.

Items are read in pages of 2000, so lists above the list view threshold can
be exported. A view whose filter uses a column that is not indexed fails on
such a list in SharePoint. Index the column, or export without the view.

## Value forms

| Field type | Written as | Example |
|---|---|---|
| Single line of text, Choice | the stored text | `Open` |
| Multiple lines of text | the stored text; rich text as plain text (see below) | `Line 1` *(new line)* `Line 2` |
| Choice (multiple) | the choices, as a multi-value field | `Red;Blue` |
| Number, Currency | decimal, `.` as separator, no grouping | `1234.5` |
| Integer, Counter (ID) | whole number | `12` |
| Yes/No | `true` or `false` | `true` |
| Date only | `yyyy-MM-dd` in the site's time zone | `2024-03-01` |
| Date and time | `yyyy-MM-ddTHH:mm:ss` in the site's time zone | `2024-03-01T09:30:00` |
| Hyperlink | `address, description`, or the address when there is no other description | `https://contoso.example.com, Portal` |
| Person or group | e-mail address; login name when there is none; site groups by title | `adele.vance@contoso.example.com` |
| Lookup | the value of the lookup's shown field | `Alpha` |
| Managed metadata | the full term path of default labels | `Europe > Germany > Berlin` |

A date-time is written without an offset, as the importer reads a local time
in the site's time zone. The only exception is a local time that occurs
twice, in the hour when daylight saving time ends. Such a value gets its
offset (`2024-10-27T02:30:00+01:00`), so the importer takes the right instant.

A person who has neither an e-mail address nor a login name in the site
(for example a deleted user) is written by display name, with the warning
`export-person-unresolved`. The importer reads display names only with
`-ResolveUserDisplayNames` ([resolvers.md](resolvers.md)).

A term that is no longer in the field's term set is written as its GUID,
with the warning `export-term-not-found`.

A field type that has no value form, such as Calculated, is written as its
text, with the warning `export-type-as-text`. The importer cannot write
these types.

### Multi-value fields

In CSV and XLSX, the items of a multi-value field are joined with
`-MultiValueDelimiter` (default `;`, the importer's default). If an item
contains the delimiter, it is written unchanged with the warning
`export-delimiter-in-value`, because the importer would split it. Export
again with another delimiter, and give the importer the same one with its
`-MultiValueDelimiter`. JSON writes multi-value fields as arrays.

### Rich text

A rich-text field is written as plain text. `<br>` and the ends of
paragraphs, list items and similar blocks become line breaks. Other markup
is removed, character references such as `&amp;` are decoded, and repeated
blank lines are collapsed. The warning `export-rich-text-flattened` (once
per field) says that formatting was lost. The importer HTML-encodes rich
text, so markup in the file would show up as text after a re-import.

## File formats

- **CSV:** comma-separated, UTF-8 with BOM, a header row, quoted where
  needed. Excel opens it with the right characters.
- **XLSX:** one worksheet `Items` with a header row. Numbers and Yes/No
  values are number and boolean cells. Dates are text cells in the form
  above, because an Excel date cell has no time zone. Every other value is a
  text cell, never a formula.
- **JSON:** UTF-8 without BOM, a root array with one object per item. The
  property names are the column headers. Numbers and booleans are JSON
  values, multi-value fields are arrays, and empty values are `null`.

The file is written only after all items were read and formatted. It is
first written to a temporary file in the target directory and then moved to
the target. A failed export leaves no partial file and does not touch an
existing one.

## The result

The command returns an `SPListImport.ExportResult`:

| Property | Content |
|---|---|
| `Path`, `Format` | the file and its format |
| `SiteUrl`, `List`, `View` | where the items came from |
| `Columns` | one entry per column: `Header`, `InternalName`, `Type` |
| `ItemCount` | the number of exported items |
| `Warnings` | one entry per warning: `Code`, `Field`, `ItemId`, `Message` |

Warnings and messages name fields and item IDs, never values. Each kind of
warning is also written once to the warning stream, with the number of
items it concerns. A run that cannot complete ends with a terminating error
whose ErrorId starts with `SPListImport.`, for example
`SPListImport.ExportFileExists` or `SPListImport.ExportFieldNotFound`.

## The round trip

```powershell
$site = 'https://contoso.sharepoint.com/sites/Projects'
Export-SPListData -SiteUrl $site -List Projects -Path ./projects.xlsx
# ... edit projects.xlsx ...
Import-SPListData -Path ./projects.xlsx -SiteUrl $site -List Projects -WriteMode upsert -KeyFields Code
```

The default export has no `ID` column, because the importer cannot write
it. To update the items you exported, use a key field (`-KeyFields`) that
identifies each item, such as a unique code. Items whose rows you did not
change are reported as `Unchanged`. See
[import-execution.md](import-execution.md) for write modes.

## Limits

- **Memory:** all items are held in memory before the file is written. This
  is fine for tens of thousands of items. For larger lists, export a view
  with a filter, or several views.
- **Lookup labels:** a lookup is written as the shown value. If two items of
  the lookup list share that value, the importer reports `lookup-ambiguous`.
  The export cannot write another field of the lookup list yet; make the
  shown values unique, or fix those cells by hand.
- **Lookups into other sites:** the shown value is written; the importer
  resolves it only in its own site.
- **Rich text** loses its formatting (see above).
- **Formula injection:** values that start with `=`, `+`, `-` or `@` are
  written unchanged, because the importer must read them back as they are.
  Opening an exported CSV from an untrusted list in Excel can run such a
  value as a formula. XLSX cells are always text or numbers, never formulas.
- **Not exported:** attachments, version history, and document libraries.
