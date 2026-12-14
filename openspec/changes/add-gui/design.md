# Design

## Context

The engine (`src/`, module `SPListImport`) exports only `Import-SPListData`.
After `add-import-result-details`, a call with `-IncludeDetails` returns the
mapping (all rows with `Origin`), the mapping issues, the writable target
fields and the records with converted values and issues. Profiles are JSON
validated against `schemas/import-profile.schema.json`. `mapping` maps a
source field to a target internal name or `null`. The write stage reports
progress with `Write-Progress`. A real import asks for confirmation through
`ShouldProcess` (`ConfirmImpact High`).

Decisions from the exploration (2026-12-14):

- audience: admins who use PowerShell, and power users;
- Windows only;
- a profile editor plus dry-run viewer, with a full dry run per check;
- typical imports have a few thousand rows and recur.

## Goals / Non-Goals

**Goals:**

- Set up and check a profile visually, and save it for the command line.
- Keep every safety guarantee visible in the UI.
- Keep the GUI's logic testable on Linux CI.

**Non-Goals:**

- macOS/Linux, a staged engine API, editing conversion options.
- Hosting the engine from compiled code. The GUI is PowerShell plus XAML,
  in the same process as the engine (req-de.md §2.3: PnP PowerShell is not
  hosted from C#).

## Decisions

### D1: Separate module in `gui/SPListImport.Gui/`

The module has its own manifest, with `RequiredModules` set to
`SPListImport` at the same version, and it exports `Show-SPListImportGui`.
It lives outside `src/` so that the engine module, its single-entry-point
requirement and its manifest tests are untouched. Its parts:

- `Logic/*.ps1`: plain PowerShell functions with no WPF types: profile
  model, mapping table model, check fingerprint, import gating, command
  line text. Pester tests them on Linux.
- `Views/*.xaml`: WPF windows and dialogs, loaded with
  `[System.Windows.Markup.XamlReader]::Load`.
- `Show-SPListImportGui.ps1`: OS check, window wiring, worker.

The manifest does not restrict the platform, so the module loads on Linux
for the logic tests. `Show-SPListImportGui` checks `$IsWindows` first and
throws `SPListImport.GuiNotSupported`.

Alternative considered: WinForms. Rejected. WPF's DataGrid binds to
PSObjects, supports per-cell styling for marked values, and XAML keeps the
layout out of the code.

### D2: One long-lived worker runspace

All engine calls (check, import) run in **one** background runspace, which
lives as long as the window. It imports `SPListImport` once, so the
engine's connection cache and the PnP connection stay inside that
runspace, and later checks reuse them. Calls run one at a time. The UI
disables Check and Import while one runs. Results and progress return to
the UI thread through the WPF `Dispatcher`.

This avoids sharing a PnP connection across runspaces. Whether interactive
sign-in (browser or device code) works from a background runspace, and how
its prompts reach the user, is not proven. Task 1.1 is a spike that checks
this before anything else is built. If it fails, the fallback is to sign
in on the UI thread at the first check and run the check there with a busy
indicator. The design is then updated.

### D3: Check fingerprint gates Import

After a successful check, the GUI stores a fingerprint:

- a hash of the profile JSON it checked (the canonical serialization of the
  in-memory profile);
- the source file's full path, size and last write time.

Import is enabled only when all of these hold:

- the current fingerprint equals the stored one;
- the check had no run error;
- `ToCreate + ToUpdate > 0`, from the record actions and statuses.

The fingerprint is computed again when Import is clicked, which catches a
source file overwritten while the window was idle.

### D4: Confirmation dialog, then `-Confirm:$false`

The GUI's own dialog replaces the console `ShouldProcess` prompt, which
cannot be answered from a worker runspace. The dialog names:

- the site, the list and the write mode;
- the counts to create and to update from the current check;
- the profile path.

Only after the user confirms does the worker run
`Import-SPListData -ProfilePath <path> -Execute -IncludeDetails -Confirm:$false`.
This is the only place the GUI passes `-Confirm:$false`. Cancelling sends
nothing to the worker.

### D5: Import runs the saved profile; the profile stores the full mapping

Import always runs from a saved profile file. The run in the GUI is then
exactly the run on the command line, which the GUI shows (requirement
"Equivalent command line"). On save, `mapping` is written for **every**
source field of the last check: the target internal name, or `null` for
ignored fields. Automatic choices are frozen, so a recurring run does not
change behavior when the list gains a similarly named field.

Saving edits the profile as a JSON object tree. Keys the GUI does not edit
keep their values and order. The result is validated with the engine's
profile validation before it is written, and an invalid result is not
written. The GUI never writes credentials. The connection settings stay as
they were in the opened profile.

### D6: Progress through the worker's progress stream

The worker's `Progress` stream (from the write stage's `Write-Progress`)
is forwarded to a progress bar. A check shows an indeterminate indicator,
because the earlier stages do not report progress.

### D7: CI

- Linux (existing job): `build/Invoke-Checks.ps1` lints `gui/` and runs
  `tests/Unit/Gui/` with the logic functions.
- Windows (new job in `.github/workflows/checks.yml`): import the module,
  load every XAML view, and build the main window without showing it.
  There is no click automation. The full flow is a manual checklist
  (`tests/Manual/gui-checklist.md`) run against the test list.

## Risks / Trade-offs

- [Interactive sign-in from the worker] → Spike first (task 1.1), with a
  fallback (D2).
- [A profile mapping points to a field that no longer exists, so the check
  aborts and gives no `TargetFields` to edit] → The GUI shows the error and
  offers to remove the mapping entries named in it, then check again.
- [A check takes 5-15 s per mapping change] → Accepted for the audience's
  sizes. A staged API stays possible later.
- [Windows-only code in a repo whose CI runs on Linux] → Logic is kept
  out of the views. The Windows job catches XAML load errors.
- [WPF needs an STA thread; pwsh's main thread is STA on Windows] → The
  window runs on the calling thread with `ShowDialog()`, and the worker
  runs in its own runspace.

## Open Questions

- Should the GUI also offer site and list pickers (lists read from the
  site) instead of text fields? Not required by the spec. Decide after the
  spike, which shows how cheap a list query is from the worker.
