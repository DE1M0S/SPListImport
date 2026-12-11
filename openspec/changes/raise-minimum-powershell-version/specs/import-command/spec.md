## ADDED Requirements

### Requirement: Supported PowerShell versions
SPListImport SHALL support PowerShell 7.4.6 and later. On an older PowerShell, loading the module SHALL fail with a message that names the installed and the required version, and no import command SHALL become available. Nothing is read and no connection to SharePoint is made.

#### Scenario: Older PowerShell
- **WHEN** the user loads the module on PowerShell 7.4.5
- **THEN** loading fails with a message naming version 7.4.5 and the required 7.4.6, and `Import-SPListData` is not available

#### Scenario: Oldest supported PowerShell
- **WHEN** the user loads the module on PowerShell 7.4.6 and runs `Import-SPListData -Path projects.csv -SiteUrl https://contoso.sharepoint.com/sites/Projects -List Projects -ProfilePath ./profiles/projects.json`
- **THEN** the profile is validated and the dry run completes as on any later version
