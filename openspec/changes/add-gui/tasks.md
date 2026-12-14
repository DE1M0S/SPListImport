# Tasks

Prerequisite: `add-import-result-details` is implemented and merged.

## 1. Spike (Windows, before anything else)

- [ ] 1.1 On Windows with pwsh 7.6, build a throwaway WPF window that starts a long-lived worker runspace (D2), imports `SPListImport` there, and runs a dry run against the test list with interactive browser sign-in and then device-code sign-in. Check that sign-in works, that a second dry run reuses the connection, and that `Write-Progress` from a real import reaches the UI thread. Record the result in `design.md` (D2). If sign-in fails from the worker, switch to the fallback and update D2 before continuing.

## 2. Module skeleton

- [ ] 2.1 Create `gui/SPListImport.Gui/` with manifest (`RequiredModules` `SPListImport` at the same version, exports `Show-SPListImportGui`), module file, `Logic/` and `Views/` (D1).
- [ ] 2.2 `Show-SPListImportGui` throws `SPListImport.GuiNotSupported` on non-Windows before reading anything. Unit test on Linux.
- [ ] 2.3 Extend `build/Invoke-Checks.ps1` to lint `gui/` and to run `tests/Unit/Gui/` (already covered by `tests/Unit`). Add a manifest test for the new module.

## 3. Logic (no WPF types; unit-tested on Linux)

- [ ] 3.1 Profile model: open and validate a profile file (invalid → errors, no state change); edit source, worksheet, site, list, write mode and key fields; serialize preserving all other keys and their order; validate before writing; never write credentials (D5). Tests: options preserved, invalid result not written, round trip unchanged.
- [ ] 3.2 Mapping table model from a detailed result: rows per source field with target and origin, target choices = writable fields not used by another row, set target / set none, full mapping for save (D5). Tests: duplicate target prevented, ignored field saved as `null`.
- [ ] 3.3 Check fingerprint and import gating (D3): profile hash plus source path, size and last write time; Import enabled only if current, no run error, and something to create or update. Tests for each condition, including a source overwritten after the check.
- [ ] 3.4 Confirmation text and equivalent command lines (D4, requirement "Equivalent command line"). Tests: insert, update and upsert wording with counts, quoting of paths with spaces.
- [ ] 3.5 Preview model: records with locator, status and values, per-value issue marks, status filter. Tests with an invalid record and a planned update.

## 4. Views and wiring (Windows)

- [ ] 4.1 Main window XAML: inputs, Check, mapping table, preview grid with marked cells and status filter, counts, Save, command line, Import, progress bar.
- [ ] 4.2 Confirmation and result dialogs (D4, requirement "Progress and result").
- [ ] 4.3 Wire the worker (D2): check and import calls, progress forwarding (D6), Check and Import disabled while busy, and errors shown with the report path when there is one.
- [ ] 4.4 Handle a check that aborts on a profile mapping entry for a missing field: show the error and offer to remove the named entries (design, risks).

## 5. CI and manual test

- [ ] 5.1 Add a Windows job to `.github/workflows/checks.yml` that imports the module, loads every XAML view and builds the main window without showing it (D7).
- [ ] 5.2 Write `tests/Manual/gui-checklist.md`: open, edit, check, change the mapping (Import disabled), check again, save, cancel the confirmation (nothing written), import, verify the counts and the report. Run it once against the test list and record the date in `docs/SESSION_LOG.md`.

## 6. Documentation

- [ ] 6.1 Write `docs/gui.md` (start, workflow, safety behavior, Windows only, what is not editable). Update the README, and the AGENTS.md repository structure (`gui/`, `tests/Manual/`).

## 7. Verification

- [ ] 7.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md` (archive item after `add-import-result-details`, after the manual checklist has run, and a Done entry).
