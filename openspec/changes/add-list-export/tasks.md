# Tasks

## 1. Command and checks

- [x] 1.1 Add `Export-SPListData` to `src/SPListImport.psm1` with the parameters of D1 (connection parameters copied with their validation and help) and comment-based help with examples. Export it from the manifest and the module, and update the exported-command note in `AGENTS.md`. Verify: `Get-Command Export-SPListData` lists the parameters; the existing manifest test still passes.
- [x] 1.2 Add `src/Export/ExportCommand.ps1` with the pre-connection checks: the format comes from the extension or `-Format`, and an unknown extension stops naming `csv`, `xlsx`, `json`; an existing file without `-Force` stops naming the file; the site URL check is reused. It also builds the options object with `siteUrl`, `listName` and `connection`. Unit tests: each check stops before `Connect-PnPOnline` is called.
- [x] 1.3 Give `Get-ImportTargetSchema` a permission purpose (D2): the import keeps its write-mode checks, and the export needs `ViewListItems` only. Unit tests: export with view-only permission passes; import behavior unchanged (existing tests).

## 2. Fields and items

- [x] 2.1 Field selection (D3) and headers (D4): the default writable and supported fields in schema order; `-Fields` by internal name, then display name; an unknown name stops before reading items; display-name headers with the internal-name fallback for ambiguous names. Unit tests for the spec scenarios "Default fields", "Selected fields", "Unknown field", "Display name" and "Ambiguous display name".
- [x] 2.2 Item reading (D5): pages of 2000 without a view; with `-View`, the view's query and fields (base field for `LinkTitle`, others not in the list skipped); folder items skipped; an unknown view stops naming it. Unit tests with mocked `Get-PnPListItem` and `Get-PnPView`, including the `-Query` text and a folder item.

## 3. Value formatting

- [x] 3.1 Add the formatter registry (`src/Export/ValueFormatters.ps1`, D6) and the formatters for Text, Note, Choice, MultiChoice, Number, Currency, Integer, Counter, Boolean and URL, plus the `export-type-as-text` fallback. Unit tests per type, including the URL forms and a Currency value.
- [x] 3.2 Dates (D8): site time zone, date-only fields, and the offset for an ambiguous local time. Unit tests: Berlin summer and winter times, a date-only field, and 2024-10-27 02:30 in both instants.
- [x] 3.3 People and lookups (D7): e-mail, login name, site group title, and the display name with `export-person-unresolved`; lookup values and LookupMulti lists. Unit tests with one `Get-PnPUser` and one `Get-PnPGroup` call for many items.
- [x] 3.4 Terms (D7): term paths from one `Read-ImportTermSetTree` per term set; the GUID with `export-term-not-found`; multi-value terms. Unit tests with the term tree of the resolver tests.
- [x] 3.5 Rich text (D9): flattening with `export-rich-text-flattened` once per field. Unit tests for paragraphs, `<br>`, entities and nested markup.

## 4. Files and result

- [x] 4.1 Writers (D10): CSV (BOM, join with `-MultiValueDelimiter`, `export-delimiter-in-value`), XLSX (typed cells, dates as text, no formulas) and JSON (arrays, numbers, booleans, `null`). Write through a temporary file and move; `-Force` overwrites. Unit tests: content per format; no file after a failure in the second page; an existing file is unchanged without `-Force`.
- [x] 4.2 Result object and messages (D11): `SPListImport.ExportResult`, `Write-Progress` per page, and an Information summary without values. Unit tests: result properties; no value appears in the Information, Warning or Verbose streams.
- [x] 4.3 Read-only and round-trip tests: every SharePoint write cmdlet is mocked to throw during an export of all field types. A list with every supported type is exported to CSV, XLSX and JSON and imported from each file as a dry run with the same mocked schema. Every field maps to itself and every converted value equals the item's value.
- [ ] 4.4 Integration test `tests/Integration/ListExport.Tests.ps1` (opt-in, the test list from `tests/Integration/README.md`): export the test list to CSV, then run `Import-SPListData` on that file as an `upsert` dry run with `-KeyFields ItCode` into the same list. Every record that has an `ItCode` is `Unchanged`, and no SharePoint item changed (snapshot before and after). Document it in the README. Verify: without the environment variables the test is skipped; it runs on the tenant before archive.

## 5. Documentation

- [x] 5.1 New `docs/export.md`: parameters, value forms per type, headers, views, warnings, the round trip, the limits (memory, lookup labels, rich text, formula warning). README: section "Export a list" and a Contents entry. `docs/resolvers.md` and `docs/conversion.md`: link to the export's value forms. Verify: the links resolve.

## 6. Verification

- [ ] 6.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md`: an archive item (after 4.4 has run on the tenant) and a Done entry.
