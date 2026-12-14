# Spec Delta

## ADDED Requirements

### Requirement: SharePoint export values option
`options` MAY contain `sharePointExportValues`, a boolean, in every profile version. Without it, the default `false` applies. The command-line switch `-SharePointExportValues` SHALL override the profile's value, and `-SharePointExportValues:$false` SHALL turn it off.

#### Scenario: Option from the profile
- **WHEN** a profile contains `"options": {"sharePointExportValues": true}` and the command line does not set the switch
- **THEN** values in the SharePoint export notation are read as described in value-conversion

#### Scenario: Turned off on the command line
- **WHEN** the profile sets `sharePointExportValues` to `true` and the command line sets `-SharePointExportValues:$false`
- **THEN** a lookup value `Alpha;#17` is resolved as the label `Alpha;#17`

#### Scenario: Wrong type
- **WHEN** a profile contains `"options": {"sharePointExportValues": "yes"}`
- **THEN** loading fails and the error points to `/options/sharePointExportValues`
