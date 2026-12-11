# Tasks

Prerequisites: `add-column-mapping` is implemented, and so is the conversion
pipeline the dry run uses (`value-conversion`, `field-resolvers`,
`record-validation`) for the preview. All tests run without SharePoint, with
resolvers and PnP cmdlets mocked.

## 1. Suggestions

- [x] 1.1 Implement Levenshtein similarity with both normalizations and the transliteration-equality rule (design D1). Verify with Pester test cases: `Responsible Persn`/`Responsible Person`, `Faellig am`/`Fällig am` (score 1.0), `Proj. Lead`/`Project Lead`, `Comment`/`Status` (below threshold), short names
- [x] 1.2 Implement the suggestion list (only unmapped writable supported targets, at most 3, sorted by score then display name). Verify with Pester tests, including determinism under shuffled descriptors
- [x] 1.3 Report suggestions as warnings (`mapping-suggestion`) in non-interactive dry runs without changing the mapping. Verify with a Pester test that the mapping result is identical with and without suggestions

## 2. Interactive mapping

- [x] 2.1 Implement the dialog logic with an injectable prompt function and the precedence parameter > interactive > profile (D2, D3). Verify with Pester tests using a scripted prompt: accept, choose another target, ignore, ignore all remaining
- [x] 2.2 Implement the non-interactive host check. Verify with a Pester test that runs `pwsh -NonInteractive` with `-InteractiveMapping` and expects the error before any source read (mock the adapter and assert it is not called)
- [x] 2.3 Verify with a Pester test that interactively confirmed mappings go through the `column-mapping` validation (an interactive choice of a target already claimed by the parameter mapping is not offered)

## 3. Preview

- [x] 3.1 Implement the preview rendering on the dry-run pipeline (D4). Verify with a Pester test: 5 records, the locators shown, values truncated at 40 characters, invalid cells marked with their issue listed
- [x] 3.2 Verify with a Pester test that a preview combined with `-Execute` renders before the ShouldProcess prompt and that `Add-PnPListItem` is not called when the confirmation is declined

## 4. Save profile

- [x] 4.1 Implement `-SaveProfile` (D5) with overwrite confirmation and `-WhatIf` support. Verify with Pester tests: the new file content matches the expected JSON, an existing file is untouched on decline, and no key matching the secret deny list is written
- [x] 4.2 Verify with a Pester test that a saved profile, loaded again, produces the identical mapping without any prompt (round trip)
- [x] 4.3 Take `-InteractiveMapping`, `-Preview` and `-SaveProfile` off the reserved-parameter table (`src/Core/ReservedParameters.ps1`, change `reject-unimplemented-parameters`) and remove the "Not implemented yet" marker from their help. Verify with `tests/Unit/Core/ReservedParameters.Tests.ps1` (update its expected parameter list)

## 5. Documentation

- [x] 5.1 Document suggestions, the dialog, the preview and saving profiles in `docs/mapping.md` (section "Mapping assistance"), with a console transcript example. Verify the transcript matches the scripted-prompt test

## 6. Integration check

- [x] 6.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
