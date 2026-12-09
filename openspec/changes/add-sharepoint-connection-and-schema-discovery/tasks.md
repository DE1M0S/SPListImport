# Tasks

Prerequisites: `add-source-adapter-architecture` and the module skeleton from
`import-command` are implemented. Unit tests mock all PnP cmdlets
(`Connect-PnPOnline`, `Get-PnPConnection`, `Get-PnPList`, `Get-PnPField`);
real SharePoint is only used in `tests/Integration`.

## 1. Connection

- [x] 1.1 Implement the SharePoint Online URL check (design D4). Verify with Pester tests for an online URL, an on-premises URL, `http://`, and a national-cloud host, and that no PnP cmdlet is called for rejected URLs
- [x] 1.2 Implement connection resolution (D1: explicit object → current connection to the same site → module cache → connect from parameters) with `-ReturnConnection`. Verify with Pester tests that assert which branch is taken and that `Connect-PnPOnline` is called with the expected parameter set (interactive, device code, certificate thumbprint, certificate file) and never with `-PersistLogin`
- [x] 1.3 Implement the "client ID required" error and the profile secret-key guard (D3). Verify with Pester tests: the missing client ID fails before any `Connect-PnPOnline` call, and a profile with `clientSecret` is rejected with the key named and the value absent from the message
- [x] 1.4 Implement target-list resolution (title, URL, ID) with distinct errors for not found, document library and access denied. Verify with Pester tests using mocked `Get-PnPList` results and exceptions
- [x] 1.5 Implement the add-permission check (D8) as a warning in dry run and an error before the first write in a real import. Verify with Pester tests for both modes
- [x] 1.6 Verify with a Pester test that a log and report produced after a certificate login contain neither the certificate password nor any token string (scan the output files for the mocked secret values) (2026-12-09, user decision: the output streams and errors are tested here; the report files are covered by add-import-reporting task 3.1, because the report stage does not exist yet)

## 2. Schema discovery

- [x] 2.1 Implement descriptor building from mocked typed field objects (D5) for Text, Note, Number, Currency, Boolean, DateTime, Choice, MultiChoice, User, UserMulti, Lookup, LookupMulti, URL, TaxonomyFieldType and TaxonomyFieldTypeMulti. Verify with Pester tests that compare each descriptor with an expected hashtable
- [x] 2.2 Implement the exclusion rules from `src/SharePoint/ExcludedFields.psd1` in the fixed order (D6). Verify with Pester tests for each reason (read-only, hidden, system field, computed type) and that the first matching reason wins
- [x] 2.3 Implement the supported classification through the converter registry (D7). Verify with a Pester test that registers a fake converter for `Location` and sees the field switch from unsupported to supported
- [x] 2.4 Implement the dry-run field overview and unsupported-field list. Verify with a Pester test on a 12-field mocked list (7 writable) that checks the counts and reasons in the output
- [x] 2.5 Verify with a Pester test that schema discovery calls only read cmdlets (assert that no `Add-PnPField`, `Set-PnPField`, `Remove-PnPField`, `Set-PnPList` or `Add-PnPContentType*` mock is invoked)

## 3. Integration and documentation

- [ ] 3.1 Add an opt-in integration test (`tests/Integration/SchemaDiscovery.Tests.ps1`) against a dedicated test list with one field of each supported type and a calculated field. Verify it produces the expected descriptors and leaves the list schema unchanged (compare the field XML before and after)
- [x] 3.2 Document the authentication options, the required Entra ID app registration and its minimal permissions, and the excluded-field rules in `docs/sharepoint-connection.md`. Verify each documented parameter exists on `Import-SPListData`

## 4. Integration check

- [x] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
