# import-profiles Specification

## Purpose

Defines reusable import profiles: versioned JSON files that hold the target,
source options, mapping and import options of a recurring import. They are
validated strictly, and they can never hold secrets or switch off the dry
run.

## Requirements

### Requirement: Profile file format
An import profile SHALL be a UTF-8 JSON file whose root object contains `schemaVersion` with the value 1. A profile with a missing or unsupported `schemaVersion` SHALL be rejected, and the error SHALL name the supported versions.

#### Scenario: Unsupported version
- **WHEN** a profile contains `"schemaVersion": 2`
- **THEN** loading fails and the error states that version 1 is supported

### Requirement: Profile content
A profile MAY contain `siteUrl`, `listName`, `source` (`path`, `format`, `worksheet`, `headerRow`, `delimiter`, `encoding`, `recordPath`), `mapping` and `options` (`culture`, `multiValueDelimiter`, `dateFormats`, `batchSize`, `continueOnError`, `lookupKeyFields`, `duplicateCheckFields`), plus `$schema` for editor support. Every such key SHALL be optional.

#### Scenario: Minimal profile
- **WHEN** a profile contains only `schemaVersion`, `siteUrl` and `listName`
- **THEN** it is valid, and the source, mapping and options come from the command line or defaults

#### Scenario: Full profile
- **WHEN** a profile sets every documented key with valid values
- **THEN** it is valid and all values are available to the import

### Requirement: Shipped JSON Schema
The repository SHALL ship `schemas/import-profile.schema.json` (JSON Schema 2020-12). A profile SHALL be accepted by the tool only if it is valid against this schema and the additional rules of this capability, and the schema SHALL NOT depend on PowerShell-specific constructs.

#### Scenario: Editor validation
- **WHEN** a profile references the schema through `$schema` and an editor validates it
- **THEN** the editor reports the same structural errors as the tool

### Requirement: Unknown keys rejected
A profile SHALL be rejected if it contains a key that this capability does not define, at any level, except inside `mapping` and `options.lookupKeyFields`, whose keys are user data.

#### Scenario: Misspelled option
- **WHEN** a profile contains `"options": {"batchsize": 50}`
- **THEN** loading fails and the error points to `/options/batchsize`

### Requirement: Validation errors reported together with JSON pointers
Profile validation SHALL report all errors found in one run. Each error SHALL have the JSON pointer of the offending location and a message, and validation SHALL complete before any connection to SharePoint is made.

#### Scenario: Several errors
- **WHEN** a profile has `batchSize` 0 and an unknown key `/foo`
- **THEN** one error run lists both `/options/batchSize` and `/foo`, and no SharePoint connection is attempted

### Requirement: No dry-run setting in profiles
A profile SHALL NOT be able to enable or disable the dry run. A `dryRun` key at any level outside `mapping` SHALL be rejected with a message that a real import requires the `-Execute` parameter.

#### Scenario: Legacy dryRun option
- **WHEN** a profile contains `"options": {"dryRun": false}`
- **THEN** loading fails, the error points to `/options/dryRun` and explains that only `-Execute` starts a real import

### Requirement: No secrets or authentication settings in profiles
A profile SHALL NOT contain authentication settings. A key outside `mapping` and `options.lookupKeyFields` whose name contains `password`, `secret`, `token`, `credential`, `apikey`, `connectionstring` or `certificate` (case-insensitive) SHALL be rejected with a message that secrets and authentication settings belong on the command line.

#### Scenario: Client secret in a profile
- **WHEN** a profile contains `"clientSecret": "..."`
- **THEN** loading fails with the secrets message pointing to `/clientSecret`, and the value does not appear in the error

#### Scenario: Source column named Token
- **WHEN** a profile maps the source field `Token` with `"mapping": {"Token": "TokenNumber"}`
- **THEN** the profile is valid

### Requirement: Mapping entries
`mapping` SHALL be an object whose keys are source field names and whose values are target field internal names, or null to exclude the source field from the import. Without `mapping`, the automatic mapping applies to every source field.

#### Scenario: Exclude a field
- **WHEN** the mapping contains `"Internal notes": null`
- **THEN** the source field `Internal notes` is not imported, even if it would match a target field automatically

### Requirement: Option values and defaults
`batchSize` SHALL be an integer from 1 to 1000, with default 100. `continueOnError` SHALL be boolean, default true. `culture` SHALL be `invariant` or a culture name such as `de-DE`, default `invariant`. `multiValueDelimiter` SHALL be a non-empty string, default `;`. `dateFormats` SHALL be a list of non-empty format strings. `duplicateCheckFields` SHALL be a list of target field internal names, default none.

#### Scenario: Defaults applied
- **WHEN** a profile has no `options`
- **THEN** the effective options are batch size 100, continue on error, culture invariant and multi-value delimiter `;`

#### Scenario: Unknown culture
- **WHEN** `culture` is `xx-YY`
- **THEN** loading fails and the error points to `/options/culture`

### Requirement: Site URL format
`siteUrl` SHALL be an absolute `https` URL.

#### Scenario: HTTP URL
- **WHEN** `siteUrl` is `http://contoso.sharepoint.com/sites/pmo`
- **THEN** loading fails and the error points to `/siteUrl`

### Requirement: Relative source paths
A relative `source.path` SHALL be resolved against the directory that contains the profile file, not against the current working directory.

#### Scenario: Profile next to its data
- **WHEN** `/data/weekly/profile.json` contains `"source": {"path": "export.xlsx"}` and the import is started from `/home/user`
- **THEN** the source file `/data/weekly/export.xlsx` is read

### Requirement: Suggestion threshold option
`options` MAY contain `suggestionThreshold`, an integer from 50 to 100, in every profile version. Without it, the default of 75 applies. A value given on the command line SHALL override the profile's value.

#### Scenario: Threshold from the profile
- **WHEN** a profile contains `"options": {"suggestionThreshold": 85}` and the command line sets no threshold
- **THEN** the import uses a suggestion threshold of 85

#### Scenario: Threshold out of range in a profile
- **WHEN** a profile contains `"options": {"suggestionThreshold": 101}`
- **THEN** loading fails and the error points to `/options/suggestionThreshold`
