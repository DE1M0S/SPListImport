## ADDED Requirements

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
