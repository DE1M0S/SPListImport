# Tasks

## 1. Option

- [ ] 1.1 Add `options.sharePointExportValues` (boolean) to `schemas/import-profile.schema.json`, the option path `SharePointExportValues` and the default `false` in `src/Core/Options.ps1`, and the switch `-SharePointExportValues` with help to `src/SPListImport.psm1` (D1). Add `SharePointExportValues` to `New-ImportConversionSetting`, pass it from `src/Converters/ConversionStage.ps1`, and add it to the report's option list in `src/Reporting/ImportReport.ps1`.
- [ ] 1.2 Unit tests: the profile sets it; `-SharePointExportValues:$false` overrides it; `"yes"` is rejected at `/options/sharePointExportValues`. Add the option to the valid full-profile fixture and an invalid fixture.

## 2. Conversion

- [ ] 2.1 Add `ConvertFrom-ImportExportNotation` (D2): the `Label;#ID` pairs of Lookup and LookupMulti values become the list of labels. Call it in `ConvertTo-ImportFieldValue` and in `Initialize-ImportResolution`.
- [ ] 2.2 In `Get-ImportValueItem`, split at `;#` when the option is on and the string contains it (D3).
- [ ] 2.3 In `ConvertTo-TextFieldValue`, trim Text values with the option on and add the warning `text-trimmed`; check line breaks on the trimmed text (D4).
- [ ] 2.4 Unit tests with PnP mocks for each scenario in the delta spec:
  - one pair, several pairs (LookupMulti), several pairs for a single Lookup, a label not in the target, a value without pairs, leading and trailing `;#`, an odd part count and a non-numeric ID (unchanged);
  - the cache in `Initialize-ImportResolution` holds the labels (one SharePoint query for 100 records with `Alpha;#17`);
  - `;#` splitting for MultiChoice, UserMulti and TaxonomyFieldTypeMulti; without the option, `Red;#Blue` gives `#Blue` → `choice-invalid`;
  - Text: edge line break → `text-trimmed`; inner line break → `text-line-break`; nothing to trim → no issue; a Note field and option off → unchanged; the message contains no value.

## 3. Docs

- [ ] 3.1 Update `docs/conversion.md` (multi-value delimiter, Text trimming), `docs/resolvers.md` (lookup notation), `docs/profiles.md` (option row) and README (importing a SharePoint export: `-SharePointExportValues` with `-ResolveUserDisplayNames`; troubleshooting rows for `lookup-not-found` with `;#` and `text-line-break`).

## 4. Verification

- [ ] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md`: an archive item (after `add-field-resolvers`, whose delta defines the lookup behavior) and a Done entry.
