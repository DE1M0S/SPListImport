# Tasks

## 1. Result details

- [ ] 1.1 Add the switch `-IncludeDetails` to `Import-SPListData` in `src/SPListImport.psm1`, with help text and an example (`Out-GridView` on invalid records). Pass it to the engine as a run setting that is not read from the profile (D6).
- [ ] 1.2 In `src/Core/ImportEngine.ps1`, add `Mapping` (full mapping rows, D2), `MappingIssues`, `TargetFields` (D3) and `Records` (`$context.Output.Records`, D4) to the result when the switch is set. Leave the result unchanged otherwise (D1).
- [ ] 1.3 Unit tests (PnP mocked) in `tests/Unit/Core/`:
  - a dry run without the switch has none of the four properties;
  - a dry run with the switch lists an unmapped source field with no target and an unfed writable target with no source;
  - `TargetFields` contains only writable fields;
  - an invalid record carries its issues and converted values;
  - a planned update carries action, item ID and changed fields;
  - a real import with the switch carries item IDs;
  - with the switch and without `-IncludeValuesInReport`, the report contains no values (D5);
  - a profile with `options.includeDetails` is rejected.

## 2. Documentation

- [ ] 2.1 Update `docs/import-execution.md`: the result object, the new properties, the privacy note on exporting the result (D5), and memory with large sources. Add a README example with `Out-GridView` / `Out-ConsoleGridView`.

## 3. Verification

- [ ] 3.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md` (archive item, ordered after `add-upsert`, which also changes the `import-command` result requirement, and a Done entry).
