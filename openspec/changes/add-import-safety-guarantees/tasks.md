# Tasks

Prerequisites: `add-module-skeleton-and-import-command` is implemented. The
tasks marked "after" depend on the named change being implemented.

## 1. Write restrictions

- [ ] 1.1 Add the architecture test (design D1) that scans `src/` for forbidden PnP write cmdlets. Verify it fails on a temporary file calling `Set-PnPListItem` and passes on the real `src/`
- [ ] 1.2 Add the document-library refusal in schema discovery (after `schema-discovery`). Verify with a Pester test using a mocked library (`BaseType` DocumentLibrary) that the run stops before reading records

## 2. Execution control

- [ ] 2.1 Implement the ShouldProcess confirmation with site, list and record count before the write stage (D2). Verify with Pester tests: declining writes nothing, `-Confirm:$false` writes, and `-WhatIf` behaves like a dry run
- [ ] 2.2 Show the existing item count in the confirmation when duplicate detection is not enabled (D5). Verify with a Pester test on a mocked list with 5 items

## 3. Profiles and logs

- [ ] 3.1 Reject profile keys `dryRun`/`execute` and secret-like keys at any depth (D3) (coordinate with `import-profiles`). Verify with Pester tests that the value never appears in output, error records or the log
- [ ] 3.2 Implement message templates with value interpolation only for codes that declare it (D4) (after `import-reporting`). Verify with a Pester test that an unresolved-user log line contains no other field values of the record

## 4. Validation-first and side effects

- [ ] 4.1 Verify with a Pester test that an invalid last record of 1000 is known before the first `Add-PnPListItem` call (mock records call order)
- [ ] 4.2 Report users added to the site by person fields in executing runs (D6) (after `field-resolvers`). Verify with a Pester test that a dry run reports none and makes no ensure-user call

## 5. Integration test and documentation

- [ ] 5.1 Implement the snapshot integration test in `tests/Integration/` (ID, Modified, all field values before/after; exactly the new IDs added). Verify it passes against the test list and fails when the test deliberately updates one existing item
- [ ] 5.2 Document the guarantees and the user-registration side effect in `docs/safety.md` and link it from `README.md`. Verify the links resolve
- [ ] 5.3 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
