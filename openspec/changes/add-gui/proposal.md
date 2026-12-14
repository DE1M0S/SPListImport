# Proposal

## Why

Setting up a recurring import today means writing or generating a profile,
running a dry run, reading the report, adjusting the mapping in JSON, and
running again. `-InteractiveMapping` helps with unmapped columns, but it
asks one question at a time and cannot show the converted records.

The audience for a GUI is admins who already use PowerShell, and power
users. Their imports are typically a few thousand rows and recur. They need
a tool that helps them *set up and check* a profile visually. The recurring
run then continues on the command line or in a scheduled job with the saved
profile.

req-de.md "Phase 4: Optionales GUI" lists the functions: choose the file,
choose site and list, show the automatic mapping, change it by hand,
preview the converted data, mark errors in the preview, and start the
import with progress.

## What Changes

- New module `SPListImport.Gui` (Windows only, WPF), separate from the
  engine module. It exports `Show-SPListImportGui`.
- The GUI is a **profile editor and dry-run viewer**:
  - open an existing profile or start a new one;
  - set the source file, worksheet, site URL, list, write mode and key
    fields;
  - **Check**: run a dry run (`Import-SPListData -IncludeDetails`, change
    `add-import-result-details`) and show the counts;
  - mapping table: change the target of each source field, or ignore it;
  - preview grid: records with status and converted values, invalid
    records and fields with issues marked, filter by status;
  - save the profile (schema-valid, other content preserved);
  - show the equivalent command line;
  - **Import**: only after a current check, from the saved profile, after
    a confirmation dialog that shows what will be written, with progress
    and the final counts and report path.
- Any change after a check disables **Import** until the next check.
- On macOS or Linux, `Show-SPListImportGui` fails with
  `SPListImport.GuiNotSupported`. The engine stays cross-platform.
- CI: GUI logic unit tests on Linux, plus a Windows job that loads the
  module and its views.
- Docs: new `docs/gui.md`, README, AGENTS.md repository structure.

Out of scope:

- macOS and Linux (user decision, 2026-12-14).
- A staged engine API. Every check is a full dry run, about 5-15 s for a
  few thousand rows (decision 2026-12-14).
- Editing conversion options (culture, date formats, lookup key fields,
  and so on). They stay as in the profile and are preserved.
- Creating lists or fields, scheduling runs, resume from the GUI.
- Distribution through the PowerShell Gallery.

## Capabilities

### New Capabilities

- `gui`: the Windows GUI for setting up, checking and running an import
  profile on top of `Import-SPListData`.

### Modified Capabilities

None. The engine's single public entry point stays `Import-SPListData` in
the module `SPListImport`. The GUI is a separate module that calls it.

## Impact

- Code: new module under `gui/SPListImport.Gui/` (manifest, PowerShell
  logic, XAML views), unit tests under `tests/Unit/Gui/`,
  `build/Invoke-Checks.ps1` (lint and test the new module),
  `.github/workflows/checks.yml` (Windows job).
- Depends on `add-import-result-details` (implemented first).
- Safety guarantees: unchanged, and the GUI must keep them visible:
  - dry run is the default: **Check** is a dry run, and **Import** needs a
    separate confirmation dialog;
  - validation first: **Import** is enabled only when the last check
    matches the current profile and source;
  - writes limited to the write mode: the dialog names the write mode and
    the counts to create and update.
- Privacy: converted values are shown in the GUI and held only in memory.
  The GUI writes no values to disk. Profiles hold no secrets.
- Historical requirements: req-de.md "Phase 4: Optionales GUI".
