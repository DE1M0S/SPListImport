# Spec Delta

## Purpose

A Windows GUI that helps admins and power users set up, check and run an
import profile on top of `Import-SPListData`, without changing how the
import itself works.

## ADDED Requirements

### Requirement: Windows only
`Show-SPListImportGui` SHALL open the GUI on Windows. On any other operating system it SHALL fail with the error `SPListImport.GuiNotSupported` before opening a window, reading a profile or connecting to SharePoint. The engine module SHALL NOT depend on the GUI module.

#### Scenario: Started on Linux
- **WHEN** the user runs `Show-SPListImportGui` on Linux
- **THEN** the command fails with `SPListImport.GuiNotSupported` and nothing is read

#### Scenario: Engine without GUI
- **WHEN** the user imports only the module `SPListImport` on Linux and runs a dry run
- **THEN** the dry run works as before

### Requirement: Open or start a profile
The GUI SHALL let the user open an existing import profile or start a new one. A profile that fails validation SHALL NOT be opened. The GUI SHALL show the validation errors instead.

#### Scenario: Open a valid profile
- **WHEN** the user opens `./profiles/weekly.json`, a valid profile for the list `Projects` on `https://contoso.sharepoint.com/sites/Projects`
- **THEN** the GUI shows its source, site, list, write mode and mapping

#### Scenario: Open an invalid profile
- **WHEN** the user opens a profile whose `writeMode` is `merge`
- **THEN** the GUI shows the validation error and keeps the previous state

### Requirement: Editable import inputs
The GUI SHALL let the user set the source file, the worksheet, the site URL, the list name, the write mode and the key fields. Profile content that the GUI does not edit SHALL be kept unchanged when the profile is saved.

#### Scenario: Conversion options preserved
- **WHEN** the user opens a profile with `options.culture` set to `de-DE`, changes the list, and saves
- **THEN** the saved profile has the new list and still has `options.culture` set to `de-DE`

### Requirement: Check runs a dry run
The GUI SHALL offer a Check action that runs a dry run of the current inputs and mapping and shows its counts per status. The GUI SHALL stay responsive while the check runs. A check that fails SHALL show the error message and SHALL count as no check.

#### Scenario: Successful check
- **WHEN** the user checks a profile for `projects.csv` with 1,200 rows, of which 15 are invalid
- **THEN** the GUI shows 1,185 valid and 15 invalid records, and nothing is written to the list

#### Scenario: Check fails
- **WHEN** the user checks a profile whose list `Projekte` does not exist on the site
- **THEN** the GUI shows the error naming the list, and Import stays disabled

### Requirement: Mapping table
After a check, the GUI SHALL show every source field with its target field or none, and how the target was chosen. The user SHALL be able to set a source field's target to any writable field of the list, or to none. The GUI SHALL NOT allow two source fields to have the same target.

#### Scenario: Change a target
- **WHEN** the source field `Kosten` is unmapped and the user sets its target to `Budget`
- **THEN** the mapping table shows `Kosten` → `Budget`, and `Budget` is no longer offered for other source fields

#### Scenario: Ignore a column
- **WHEN** the user sets the target of `Notes` to none
- **THEN** `Notes` is not imported in the next check

### Requirement: Preview with marked errors
After a check, the GUI SHALL show the records with their source location, status and converted values. Invalid records and the values that caused an issue SHALL be marked, and each issue's message SHALL be visible. The user SHALL be able to filter the records by status.

#### Scenario: Invalid record marked
- **WHEN** a check finds that row 7 has the budget `abc` for a Number field
- **THEN** row 7 is marked invalid, its `Budget` value is marked, and the issue message is shown for it

#### Scenario: Filter by status
- **WHEN** the user filters the preview to `Invalid`
- **THEN** only invalid records are shown

### Requirement: Changes invalidate the check
Any change to the inputs or the mapping after a check, and any change to the source file since the check, SHALL mark the check as outdated and SHALL disable Import until the user checks again.

#### Scenario: Mapping changed after a check
- **WHEN** the user checks, then changes the target of `Kosten`
- **THEN** Import is disabled and the GUI asks for a new check

#### Scenario: Source file changed
- **WHEN** the user checks, the source file is then overwritten, and the user clicks Import
- **THEN** the import does not start and the GUI asks for a new check

### Requirement: Import needs a current check and confirmation
Import SHALL be enabled only when the last check is current, completed without a run error, and planned at least one item to create or update. Before writing, the GUI SHALL show a confirmation dialog naming the site, the list, the write mode and the numbers of items to create and to update. Cancelling SHALL write nothing.

#### Scenario: Confirm an insert
- **WHEN** a current check planned 1,185 items to create, and the user clicks Import
- **THEN** a dialog names the list `Projects`, the write mode `insert` and 1,185 items to create, and the import starts only after the user confirms

#### Scenario: Cancel
- **WHEN** the user cancels the confirmation dialog
- **THEN** no list item is created or changed

#### Scenario: Nothing to write
- **WHEN** a current check found only invalid records
- **THEN** Import is disabled

### Requirement: Import runs the saved profile
An import SHALL run `Import-SPListData` with the saved profile file. If the current inputs are not saved, the GUI SHALL ask the user to save them first. The import itself SHALL behave exactly as the same command on the command line.

#### Scenario: Unsaved changes
- **WHEN** the user clicks Import on a new, unsaved profile with a current check
- **THEN** the GUI asks for a file name, saves the profile, and then shows the confirmation dialog

### Requirement: Progress and result
During an import the GUI SHALL show its progress. When it ends, the GUI SHALL show the counts per status and the path of the report. When the import fails with an error, the GUI SHALL show the error and the report path if a report was written.

#### Scenario: Import with failures
- **WHEN** an import creates 1,180 items and 5 records fail
- **THEN** the GUI shows `Created` 1,180, `Failed` 5 and the report path

### Requirement: Saved profiles
A profile saved by the GUI SHALL be valid against the import profile schema. It SHALL contain the mapping for every source field of the last check, with ignored fields mapped to none. It SHALL NOT contain passwords, tokens or client secrets.

#### Scenario: Save after a check
- **WHEN** the user saves after a check that mapped `Title` and `Kosten` and ignored `Notes`
- **THEN** the saved profile maps `Title` and `Kosten` to their targets and `Notes` to `null`, and it passes profile validation

### Requirement: Equivalent command line
The GUI SHALL show the command line that runs the saved profile the same way: as a dry run, and with `-Execute` for a real import.

#### Scenario: Show the command
- **WHEN** the user has saved the profile `./profiles/weekly.json`
- **THEN** the GUI shows `Import-SPListData -ProfilePath ./profiles/weekly.json` and the same command with `-Execute`

### Requirement: No values on disk
The GUI SHALL hold converted values only in memory. It SHALL NOT write record values to any file, and it SHALL NOT ask the engine to include values in its reports.

#### Scenario: Close after a check
- **WHEN** the user checks a profile, views the preview and closes the GUI without importing
- **THEN** no file other than the engine's dry-run report was written, and the report contains no record values
