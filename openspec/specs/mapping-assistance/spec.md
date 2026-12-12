# mapping-assistance Specification

## Purpose

Helps users complete and confirm a column mapping through similarity
suggestions, an interactive dialog, a preview of converted values, and saving
the confirmed mapping as a reusable profile, without ever applying a guess on
its own.

## Requirements

### Requirement: Similarity suggestions
For each source field that is unmapped or ambiguous after deterministic mapping, the importer SHALL compute up to three suggested target fields among writable, supported targets that are not yet mapped. They SHALL be ranked by name similarity, and only targets at or above the similarity threshold SHALL be suggested.

#### Scenario: Typo in a column name
- **WHEN** the source field `Responsible Persn` is unmapped and a target has display name `Responsible Person`
- **THEN** `Responsible Person` is suggested for `Responsible Persn`

#### Scenario: Nothing similar
- **WHEN** the source field `Comment` has no target above the threshold
- **THEN** no suggestion is shown for `Comment`

### Requirement: Transliteration-aware similarity
Similarity SHALL treat `ae`, `oe` and `ue` as equal to `ä`, `ö` and `ü`, so that names differing only in this spelling are suggested with the highest rank.

#### Scenario: Transliterated umlaut
- **WHEN** the source field is `Faellig am` and a target display name is `Fällig am`
- **THEN** `Fällig am` is the first suggestion for `Faellig am`

### Requirement: Suggestions are never applied automatically
A suggestion SHALL NOT change the mapping unless the user confirms it, either in the interactive dialog or by adding it as a manual mapping. In a non-interactive run, suggestions SHALL be reported as warnings in the dry run and in the report, and the source field SHALL stay unmapped.

#### Scenario: Batch run with a suggestion
- **WHEN** a non-interactive dry run has a suggestion `Responsible Persn` → `Responsible Person`
- **THEN** the field stays unmapped and the dry run shows the suggestion as a warning

### Requirement: Interactive mapping dialog
When interactive mapping is requested, the importer SHALL present each unmapped or ambiguous source field with its suggestions, and let the user accept a suggestion, choose any unmapped writable supported target, or ignore the field. Confirmed choices SHALL be applied as manual mappings and validated by the column-mapping rules.

#### Scenario: Accept a suggestion
- **WHEN** the user accepts `Responsible Person` for `Responsible Persn`
- **THEN** the mapping table shows `Responsible Persn` → `ResponsiblePerson` with origin `interactive`

#### Scenario: Ignore a field
- **WHEN** the user chooses to ignore `Internal Notes`
- **THEN** `Internal Notes` is shown as ignored with origin `interactive`

### Requirement: Interactive mode needs an interactive host
If interactive mapping is requested in a host that cannot read user input, the importer SHALL fail before reading records and state that interactive mapping needs an interactive session.

#### Scenario: Scheduled task
- **WHEN** interactive mapping is requested in a PowerShell session started with `-NonInteractive`
- **THEN** the run fails before reading records with that message

### Requirement: Import preview
When a preview is requested, the dry run SHALL show the first N candidate records, default 10, with their source locator, the converted value for every mapped target field, and their issues. The preview SHALL NOT write to SharePoint.

#### Scenario: Preview of five records
- **WHEN** a dry run is started with a preview of 5 records
- **THEN** the output shows 5 records with their locators, the converted values per target field, and any issues marked per field

#### Scenario: Preview with a real import
- **WHEN** a preview is requested together with a real import
- **THEN** the preview is shown before the import confirmation prompt, and nothing is written until the user confirms

### Requirement: Save the confirmed mapping as a profile
When the user asks to save a profile, the importer SHALL write the source options, the target site and list, the final manual mapping, including ignored fields, and the run's non-secret connection settings to the given path. It SHALL NOT write credentials, secrets or tokens, and SHALL NOT overwrite an existing file without confirmation.

#### Scenario: New profile
- **WHEN** the user confirms a mapping interactively and saves it to `projects.profile.json`
- **THEN** the file contains the site, the list, the source options and every confirmed mapping, and no secret values

#### Scenario: Existing file
- **WHEN** the target path already exists
- **THEN** the importer asks for confirmation and leaves the file unchanged if the user declines

#### Scenario: Saved connection settings
- **WHEN** the run signed in with a client ID, a tenant and a certificate file protected by a password, and the user saves a profile
- **THEN** the file has `schemaVersion` 2 and a `connection` object with the client ID, tenant and certificate path, and does not contain the password

#### Scenario: No connection settings to save
- **WHEN** the run used an existing connection object and the user saves a profile
- **THEN** the file has `schemaVersion` 1 and no `connection` object

### Requirement: Configurable similarity threshold
The similarity threshold for suggestions SHALL be configurable as an integer percentage from 50 to 100, with default 75. A target SHALL be suggested only if its similarity, in percent, is at or above the threshold. A value outside the range SHALL fail before any connection to SharePoint is made, and the error SHALL name the allowed range.

#### Scenario: Default threshold
- **WHEN** no threshold is set and a target is 76 % similar to an unmapped source field
- **THEN** the target is suggested

#### Scenario: Stricter threshold
- **WHEN** the threshold is set to 90 and a target is 76 % similar to an unmapped source field
- **THEN** the target is not suggested

#### Scenario: Looser threshold
- **WHEN** the threshold is set to 60 and a target is 65 % similar to an unmapped source field
- **THEN** the target is suggested

#### Scenario: Threshold out of range
- **WHEN** the threshold is set to 30
- **THEN** the import fails before connecting to SharePoint and the error states that the threshold must be from 50 to 100
