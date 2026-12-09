# Tasks

## 1. Schema and fixtures

- [ ] 1.1 Write `schemas/import-profile.schema.json` (JSON Schema 2020-12, `schemaVersion` const 1, `additionalProperties: false` everywhere except `mapping` and `options.lookupKeyFields`, ranges and the `https` pattern) per design D1. Verify by validating the fixtures from 1.2 with the schema alone
- [ ] 1.2 Add profile fixtures: `tests/Fixtures/profiles/valid/` (minimal, full, mapping with null, a `Token` source column) and `tests/Fixtures/profiles/invalid/` (missing/unsupported version, unknown key, misspelled `batchsize`, `batchSize` 0 and 1001, `dryRun`, `clientSecret`, `password` nested in `source`, `http` site URL, culture `xx-YY`, several errors at once). All use fictional data (contoso.sharepoint.com). Verify that each file is valid JSON

## 2. Loader and validator

- [ ] 2.1 Implement the schema layer in `src/Core/ImportProfile.psm1`, wrapping JsonSchema.Net list output into `{ pointer, message }` errors (design D2). Verify with Pester tests that the several-errors fixture yields all pointers, and with a contract test that pins the JsonSchema.Net API shape used
- [ ] 2.2 Implement the rule layer: secret-like keys outside the user-data objects (D3), `dryRun` anywhere outside `mapping`, culture lookup, and merging/deduplication by pointer with the rule message winning. Verify with Pester tests for each invalid fixture, and that no error message contains the fixture's secret value
- [ ] 2.3 Implement defaults (`culture` invariant, `multiValueDelimiter` `;`, `batchSize` 100, `continueOnError` true) and resolution of relative `source.path` against the profile directory (D6). Verify with Pester tests using `TestDrive:` and a working directory different from the profile directory
- [ ] 2.4 Verify with a Pester test (mocked `Connect-PnPOnline`) that loading an invalid profile never calls any PnP cmdlet

## 3. Example and checks

- [ ] 3.1 Add `profiles/example.json` with fictional data and a `$schema` reference. Verify it loads without errors
- [ ] 3.2 Add the profile-validation check to `build/Invoke-Checks.ps1` (D7: `profiles/*.json` and the valid fixtures must pass, the invalid fixtures must fail). Verify by running the script, then temporarily breaking `profiles/example.json` and confirming that the check fails, then reverting
- [ ] 3.3 Document the profile format, defaults, path resolution, the no-secrets and no-dry-run rules, and the migration from the req-de.md §6 layout in `docs/profiles.md`. Verify that the documented example equals `profiles/example.json`

## 4. Integration check

- [ ] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
