# Tasks

## 1. Reserved-parameter check

- [x] 1.1 Add the reserved-parameter table and `Assert-ImportParameterImplemented` in `src/Core/` (design D1–D3): `InteractiveMapping`, `Preview`, `SaveProfile` → mapping assistance; `ResumeFrom`, `IncludeUnknown` → import resume. A switch counts only when `$true`; a string parameter counts whenever bound; every requested reserved parameter is named in one `SPListImport.ParameterNotImplemented` error, with no values. Verify with Pester unit tests on the function: each parameter alone, two at once, `-Preview:$false` passes, an empty `-ResumeFrom` fails
- [x] 1.2 Call the check as the first statement of `Import-SPListData`, before `Read-ImportProfile`. Verify with Pester tests through the cmdlet: `-ResumeFrom ... -Execute` and `-ProfilePath ... -Preview` fail with `SPListImport.ParameterNotImplemented`; the profile reader, the source adapter and every PnP cmdlet (`Connect-PnPOnline`, `Add-PnPListItem`) are not invoked; no report directory or report file is created; a dry run with `-Preview:$false` runs normally

## 2. Help and documentation

- [x] 2.1 Start the `.PARAMETER` help of each reserved parameter with `Not implemented yet: using it stops the run.` (D4). Verify with a Pester test that `Get-Help Import-SPListData -Parameter <name>` contains the marker for every entry of the table, and for no other parameter
- [x] 2.2 Update the README (Limitations: the parameters stop the run instead of having no effect) and `docs/safety.md` (re-runs: `-ResumeFrom` cannot re-import by accident). Verify the wording matches the error message from 1.1

## 3. Hand-over to the implementing changes

- [x] 3.1 Add a task to `openspec/changes/add-mapping-assistance/tasks.md` and to `openspec/changes/add-import-resume/tasks.md`: remove that change's parameters from the reserved-parameter table and their help marker (D5). Verify with `openspec validate --all --strict`

## 4. Checks

- [x] 4.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (replace the "Reject the reserved Phase 3 parameters" item with a Done entry)
