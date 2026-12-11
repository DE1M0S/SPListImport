# Tasks

All tests run without SharePoint; PnP cmdlets are mocked. Both adapters must
give identical results for equivalent JSON and XML (design D2, D3).

## 1. Shared rules

- [ ] 1.1 Add the shared helper for "skipped where others deliver" (design D5) to `src/Sources/SourceRecord.ps1`: `P` covers `P` and every name starting with `P.`. Verify with Pester tests (`history` covers `history` and `history.at`, not `historyNote`)
- [ ] 1.2 Add the origin-aware collision check (D4): a field name produced both literally and as a path stops the read with `DuplicateFieldName` naming both. Verify with Pester tests for JSON (`"owner.mail"` key vs `owner` → `mail`) and XML (`<owner.mail>` element vs `<owner><mail>`)

## 2. JSON

- [ ] 2.1 Replace the top-level property split with the recursive walk (D3): objects flatten into path fields at any depth, arrays of scalars become lists, arrays containing objects or arrays are skipped, `{}` delivers nothing; duplicate keys are reported with their full path. Verify with Pester tests and fixtures for `owner.mail`, `owner.address.city`, `owner.tags`, `{}`, a nested duplicate key, and the existing flat fixtures unchanged
- [ ] 2.2 Report skipped paths (`history`, `owner.roles`) with record counts through `Details.skippedNested`, and raise `read-value-nested` per D5. Verify with Pester tests for the spec scenarios "Array of objects at a deeper level", "Value in one record, array of objects in another" and "Object in one record, null in another" (no issue)

## 3. XML

- [ ] 3.1 Replace the child-element split with the recursive walk (D3): elements with children flatten into path fields, attributes at every level become `path.@name` (XSI and namespace declarations excluded), repeated text-only elements and their attributes become lists (D6). Verify with Pester tests and fixtures for `owner.mail`, `owner.@id`, `owner.address.city`, `owner.tag`, `amount.@currency`, `tag.@id`, and the existing fixtures unchanged apart from the documented changes
- [ ] 3.2 Skip repeated elements with children and mixed content, report their paths with record counts, and raise `read-value-nested` per D5. Verify with Pester tests for the spec scenarios "Repeated phases", "Mixed content", "One phase in one record, two in another" and "Text in one record, child elements in another" (no issue)

## 4. End to end

- [ ] 4.1 Add a dry-run test with mocked SharePoint fields in which a nested value from JSON and from XML is matched automatically to a list field `OwnerMail` (display name `Owner Mail`), and one mapped manually with `-Mapping @{ 'owner.mail' = ... }`. Verify the converted values are identical for both formats and that the mapping table shows the path as the source field
- [ ] 4.2 Verify with a Pester test that a profile mapping with a path key (`"owner.mail": "OwnerMail"`) passes profile validation and is applied
- [ ] 4.3 Measure `build/Measure-Import.ps1` against a nested JSON variant of its generated data (add a `-Nested` switch). Verify it runs and record the records/s next to the flat baseline in `docs/SESSION_LOG.md`

## 5. Documentation

- [ ] 5.1 Update `docs/sources/json.md` and `docs/sources/xml.md` (nested values, paths, what is still skipped, collisions; remove the `jq` workaround), `docs/mapping.md` (paths as source names, normalization example `owner.mail` → `ownermail`) and the README (JSON and XML section; behavior change note). Verify the examples match the fixtures

## 6. Integration check

- [ ] 6.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (remove the "nested field paths" item from "Later" and add a Done entry)
