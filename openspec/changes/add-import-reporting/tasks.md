# Tasks

Prerequisites: `add-source-adapter-architecture` (record locators) is
implemented. The statuses and issues produced by validation and execution
are simulated with test doubles here.

## 1. Report model and schema

- [ ] 1.1 Write `schemas/import-report.schema.json` (JSON Schema 2020-12, `reportVersion` 1) per design D1. Verify that a hand-written valid sample and three invalid samples (missing counts, unknown status, issue without code) behave as expected with `Test-Json`
- [ ] 1.2 Implement the in-memory report model in `src/Reporting/ImportReport.psm1` (run metadata, counts, record entries, issues; empty records counted only). Verify with Pester tests that the counts add up to records read for a mixed set of statuses
- [ ] 1.3 Implement run ID generation and exclusive file creation (D3). Verify with Pester tests that two IDs from the same second differ and that an existing file is never overwritten

## 2. Renderers

- [ ] 2.1 Implement the JSON renderer. Verify with Pester tests that every rendered report validates against the schema (dry run, execute, aborted)
- [ ] 2.2 Implement the CSV renderers (records, issues, failed/unknown; D4 dialect). Verify with Pester tests: BOM present, comma delimiter, quoting of messages that contain commas and quotes, and that the failed CSV is written only when needed and lists exactly the Failed/Unknown records
- [ ] 2.3 Implement the XLSX renderer (Summary/Records/Issues sheets, filters, fixed widths, no `-AutoSize`). Verify with a Pester test that reopens the workbook and checks the sheet names and header rows

## 3. Privacy, secrets and abort safety

- [ ] 3.1 Implement value opt-in (D5) and options sanitizing (authentication method name only). Verify with Pester tests that a report built from records containing e-mail addresses contains none of them by default, and contains them only in issue `sourceValue` when opted in; and that a client secret in the input options never appears in any rendered file (search all output files). Also run this search after a mocked certificate login with a secure-string certificate password: neither the password nor a token string may appear in any report file (the report half of sharepoint-connection "No persisted secrets or tokens"; the log half is tested in `tests/Unit/SharePoint/Connection.Tests.ps1`)
- [ ] 3.2 Implement the execute-mode journal (D2) and rendering from a journal after an abort. Verify with Pester tests: a simulated abort after 3 batches renders `Aborted` with the reason, the created item IDs and the not-processed count; a leftover journal renders an `Aborted` report; the journal is deleted after a successful render
- [ ] 3.3 Verify with a Pester test that `Unknown` records are never counted as `Failed` or `Created` and that the summary warning is present

## 4. Location and logging

- [ ] 4.1 Implement the report directory default (`./reports`), directory creation, and printing the paths of the written files to the Information stream. Verify with Pester tests using `TestDrive:`
- [ ] 4.2 Route all progress messages through Information/Verbose/Warning/Error only (D6). Verify with a Pester test that `-InformationAction SilentlyContinue` suppresses the summary while the files are still written, and with a PSScriptAnalyzer run that there is no `Write-Host` in `src/Reporting/`

## 5. Documentation

- [ ] 5.1 Document the report files, columns, statuses, privacy opt-in and journal in `docs/reports.md`, with a fictional example (contoso.sharepoint.com). Verify that the example JSON validates against the schema

## 6. Integration check

- [ ] 6.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md` (move this change to Done with a summary)
