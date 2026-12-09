# Tasks

## 1. Module skeleton

- [ ] 1.1 Create `src/SPListImport.psd1`/`.psm1` and the folders `Core`, `Sources`, `Converters`, `SharePoint`, `Reporting` (design D1). Verify that `Import-Module ./src/SPListImport.psd1` succeeds and `Get-Command -Module SPListImport` lists only `Import-SPListData`
- [ ] 1.2 Add a Pester test that compares the manifest's `RequiredModules` versions with `build/dependencies.psd1`. Verify it fails when one version is changed and passes when they match
- [ ] 1.3 Add a Pester helper `tests/Unit/TestHelpers/PnPMocks.psm1` that mocks `Connect-PnPOnline`, `Get-PnPList`, `Get-PnPField` and `Add-PnPListItem`, and records calls. Verify with a self-test that a test using it makes no network call

## 2. Options and parameters

- [ ] 2.1 Implement `Import-SPListData` parameters and parameter sets (D3). Verify with Pester tests: `-SiteUrl` and `-Connection` are mutually exclusive, and missing source/list/site errors name the missing input before the source is read
- [ ] 2.2 Implement the options object with precedence defaults ← profile ← bound parameters (D4). Verify with Pester tests for an override, a default, an explicit `$false`, and a mapping merged key by key

## 3. Orchestration

- [ ] 3.1 Implement the engine stage order with stub stages (D5). Verify with a Pester test that records call order and that all records are validated before the first write
- [ ] 3.2 Implement the dry-run default and the `-Execute` gate. Verify with a Pester test that without `-Execute`, `Add-PnPListItem` is never called, even when the profile contains any key
- [ ] 3.3 Implement early failure: source, profile and format errors stop before any PnP call. Verify with a Pester test asserting `Connect-PnPOnline` is not invoked
- [ ] 3.4 Implement the result object and terminating errors with stable `ErrorId`s (D6). Verify with Pester tests for the dry-run counts example and for "some records failed does not throw"

## 4. Documentation

- [ ] 4.1 Write comment-based help for `Import-SPListData` (synopsis, every parameter, dry-run then `-Execute` example) and a `README.md` usage section. Verify that `Get-Help Import-SPListData -Full` shows every parameter

## 5. Integration check

- [ ] 5.1 Add a Pester end-to-end test with mocked PnP that follows the V1 flow (dry run, then `-Execute`) on a generated XLSX fixture. Verify it passes once the stage changes are implemented (mark as pending until then)
- [ ] 5.2 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
