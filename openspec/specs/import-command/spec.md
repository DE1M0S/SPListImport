# import-command Specification

## Purpose

Defines the public entry point of SPListImport: the `Import-SPListData`
cmdlet. It covers parameters, option precedence, the order of pipeline
stages, the result object, and the end-to-end flow that makes V1 complete.

## Requirements

### Requirement: Single public entry point
The module `SPListImport` SHALL export the cmdlet `Import-SPListData` as its only public command for running imports. Stage functions SHALL NOT be exported.

#### Scenario: Exported commands
- **WHEN** a user imports the module and lists its exported commands
- **THEN** `Import-SPListData` is listed and no internal stage function is

### Requirement: Required inputs
`Import-SPListData` SHALL require a source file path and a target list, given either as parameters or in an import profile. It SHALL require a target site URL or an existing PnP connection. If any of these is missing, it SHALL fail before reading the source and name the missing input.

#### Scenario: Missing target list
- **WHEN** the user runs `Import-SPListData -Path projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects` without a list and without a profile
- **THEN** the command fails before reading `projects.xlsx` and names the missing list

#### Scenario: Existing connection
- **WHEN** the user passes an existing PnP connection object instead of a site URL
- **THEN** the command uses that connection and does not open a new one

### Requirement: Option precedence
For every import option, a value given on the command line SHALL override the value from the import profile, and a profile value SHALL override the built-in default.

#### Scenario: Command line overrides profile
- **WHEN** the profile sets `worksheet` to `Import` and the command line sets the worksheet to `Data`
- **THEN** the worksheet `Data` is read

#### Scenario: Default applies
- **WHEN** neither the profile nor the command line sets `batchSize`
- **THEN** the built-in default of 100 is used

### Requirement: Dry run unless Execute
`Import-SPListData` SHALL run as a dry run unless the `-Execute` switch is given on the command line. No import option, profile value or environment setting SHALL turn a run into a real import.

#### Scenario: No switch
- **WHEN** the user runs the command without `-Execute`
- **THEN** the run is a dry run and no list item is created

### Requirement: Stage order
A run SHALL execute its stages in this order: read the source, discover the target schema, map fields, convert values, validate records, write records (only when executing), and produce the report. No record SHALL be written before the validation stage has completed for all records.

#### Scenario: Validation completes before writing
- **WHEN** an executing run reads 500 records
- **THEN** all 500 records have been validated before the first item is created

### Requirement: Early failure before connecting
Errors that do not depend on SharePoint (missing or unreadable source, invalid profile, unsupported format) SHALL stop the run before any connection to SharePoint is made.

#### Scenario: Invalid profile
- **WHEN** the profile file is not valid
- **THEN** the run stops with the profile error and no SharePoint request is made

### Requirement: Result object
Each run SHALL return one result object containing: whether it was a dry run, the source, the target site and list, the number of records per outcome status (`Empty`, `Invalid`, `Valid`, `Created`, `Failed`, `Unknown`), and the path of the written report.

#### Scenario: Dry-run result
- **WHEN** a dry run reads 10 records, of which 1 is empty and 2 are invalid
- **THEN** the result shows dry run = true, `Empty` 1, `Invalid` 2, `Valid` 7, and `Created` 0

### Requirement: Non-interactive operation
The command SHALL NOT prompt for input except for the confirmation of a real import. That confirmation SHALL be suppressible with `-Confirm:$false`, so that unattended runs never block.

#### Scenario: Unattended dry run
- **WHEN** a scheduled job runs a dry run with all inputs given
- **THEN** the command completes without prompting

### Requirement: Failed run signals failure
A run that could not complete (for example source unreadable, connection failed, list not found) SHALL end with a terminating error. A run that completed SHALL return its result object even if some records are `Invalid`, `Failed` or `Unknown`.

#### Scenario: Some records failed
- **WHEN** an executing run creates 8 items and 2 records fail
- **THEN** the command returns the result object with `Created` 8 and `Failed` 2 and does not throw

### Requirement: V1 end-to-end flow
A user SHALL be able, with one command per step, to: choose an XLSX file; name an existing list as target; get the list's writable fields detected; get columns mapped automatically; get values converted by field type; receive a complete validation report from a dry run; and then import the valid records and receive a report on every created and failed item.

#### Scenario: Dry run then import
- **WHEN** the user runs `Import-SPListData` on `projects.xlsx` for the list `Projects` without `-Execute`, reviews the report, and then runs the same command with `-Execute`
- **THEN** the first run creates no items and reports detected fields, the mapping, converted values and all validation errors, and the second run creates one item per valid record and reports each created item's ID and each failure

### Requirement: Reserved parameters fail until implemented
While a feature of `Import-SPListData` is not implemented, a run that requests its reserved parameter SHALL stop with the error `SPListImport.ParameterNotImplemented` before the import profile is read, before the source is read, and before any connection to SharePoint is made. The message SHALL name the parameter. A reserved switch set to `$false` SHALL NOT count as a request. Once the feature is implemented, its parameter SHALL no longer be reserved.

#### Scenario: Resume requested before resume exists
- **WHEN** the user runs `Import-SPListData -Path projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -ResumeFrom ./reports/20261209T143012Z-7f3a.report.json -Execute` while resuming is not implemented
- **THEN** the command fails with `SPListImport.ParameterNotImplemented`, the message names `-ResumeFrom`, no list item is created, the source is not read and no SharePoint request is made

#### Scenario: Reserved switch with a profile
- **WHEN** the user runs `Import-SPListData -ProfilePath ./profiles/weekly.json -Preview` while the preview is not implemented
- **THEN** the command fails with `SPListImport.ParameterNotImplemented` naming `-Preview`, and the profile is not read

#### Scenario: Reserved switch set to false
- **WHEN** the user runs a dry run with `-Preview:$false`
- **THEN** the run proceeds as if the switch had not been given

### Requirement: Reserved parameters are marked in the help
The help of `Import-SPListData` SHALL mark every reserved parameter as not implemented yet and SHALL state that using it stops the run.

#### Scenario: Help marks reserved parameters
- **WHEN** the user reads `Get-Help Import-SPListData -Parameter ResumeFrom` while resuming is not implemented
- **THEN** the help says the parameter is not implemented yet and that using it stops the run

### Requirement: Supported PowerShell versions
SPListImport SHALL support PowerShell 7.4.6 and later. On an older PowerShell, loading the module SHALL fail with a message that names the installed and the required version, and no import command SHALL become available. Nothing is read and no connection to SharePoint is made.

#### Scenario: Older PowerShell
- **WHEN** the user loads the module on PowerShell 7.4.5
- **THEN** loading fails with a message naming version 7.4.5 and the required 7.4.6, and `Import-SPListData` is not available

#### Scenario: Oldest supported PowerShell
- **WHEN** the user loads the module on PowerShell 7.4.6 and runs `Import-SPListData -Path projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -ProfilePath ./profiles/projects.json`
- **THEN** the profile is validated and the dry run completes as on any later version
