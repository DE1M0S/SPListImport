# Proposal

## Why

SPListImport only moves data into a list. Admins also need the opposite
direction: get a list's items into a file, change them in Excel and import
them again, or carry them to another list or tenant. A SharePoint "Export to
Excel" file does not round-trip. It writes lookups as `Label;#ID`, people as
display names and dates in the browser's notation, and the importer needs
the option `sharePointExportValues` and display-name resolution to read it
(changes `add-sharepoint-export-values`, `add-user-display-name-resolution`).
An export that writes the importer's own value forms makes
export → edit → import a loss-free loop.

## What Changes

- New cmdlet `Export-SPListData`. It reads the items of an existing
  SharePoint Online list and writes them to a CSV, XLSX or JSON file. It
  never changes anything in SharePoint.
- **Round-trip value forms:** each value is written in a form that
  `Import-SPListData` reads back to the same value with default options:
  - people as e-mail (login name when there is none, site group title for
    groups);
  - lookups as the lookup's shown value;
  - managed metadata as the full term path (`Europe > Germany > Berlin`);
  - dates as ISO 8601 in the site's time zone (date only for date-only
    fields);
  - numbers and booleans culture-independent;
  - URLs as `address, description`.
- **Columns:** by default every field the importer can write (writable and
  supported). `-Fields` selects fields by internal or display name, also
  read-only ones such as `ID` or `Modified`. The header is the field's
  display name. It falls back to the internal name when the display name
  is not unique or would map to another field on import.
- **Items:** by default all items, read page by page. `-View` exports the
  items and the fields of a list view: its filter, sort order and columns.
- **Multi-value fields:** CSV and XLSX cells are joined with
  `-MultiValueDelimiter` (default `;`). JSON uses arrays.
- **Safety:** the target file must not exist unless `-Force` is given.
  Values are never logged. The result object gives the path, the counts and
  the warnings.
- Connection parameters as for `Import-SPListData` (`-ClientId`, `-Tenant`,
  certificate, `-DeviceLogin`, `-Connection`).
- Docs: new `docs/export.md`, README section "Export a list", the module's
  exported command list in `AGENTS.md`.

Out of scope:

- Document libraries, attachments, version history, and the system fields
  Created, Modified, Author and Editor as importable values. They can be
  exported with `-Fields` as information, but the importer cannot write them.
- XML export (the importer reads XML since V3; it can follow later).
- Free CAML queries and filter expressions. A list view is the only filter.
- Export profiles and a saved export configuration.
- Exporting several lists, or lists with their schema, to recreate a list.
- A display-oriented format (formatted numbers, display names) that does
  not round-trip.
- Writing back by item ID (the importer's `upsert` with a key field covers
  re-import).

## Capabilities

### New Capabilities

- `list-export`: reading the items of a list and writing them to a file in
  the importer's value forms, with field and view selection.

### Modified Capabilities

None. The import side is unchanged. The round-trip requirement refers to
the existing `value-conversion` and resolver behavior; it does not change it.

## Impact

- Code: new `src/Export/` with the export command's stages (item reading,
  value formatting, file writing), reusing connection
  (`src/SharePoint/Connection.ps1`), schema discovery
  (`src/SharePoint/SchemaDiscovery.ps1`) and the term tree reader
  (`src/Converters/TaxonomyResolver.ps1`). `src/SPListImport.psm1` and the
  manifest export a second command.
- Tests: unit tests with mocked PnP cmdlets for each field type's value
  form, plus a round-trip test (export, then import as a dry run, with the
  same values); one opt-in integration test against the test list.
- Safety guarantees: none affected on the import side. The export is
  read-only towards SharePoint. It uses only read cmdlets (`Get-PnPListItem`,
  `Get-PnPField`, `Get-PnPView`, `Get-PnPUser`, the term tree), and its unit
  tests mock every write cmdlet to throw.
- Privacy: the export file contains list data, including personal data
  (e-mail addresses), by design. It is written only to the given path and
  never logged.
- Historical requirements: req-de.md names CSV, XLSX and JSON as "Exportformate"
  for reports only (FR-09, logging and reporting). A list export is new and not in req-de.md;
  it stays within its non-goals (no sync, no document migration, no
  version history).
