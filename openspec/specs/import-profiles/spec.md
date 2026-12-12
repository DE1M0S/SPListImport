# import-profiles Specification

## Purpose

Defines reusable import profiles: versioned JSON files that hold the target,
source options, mapping and import options of a recurring import. They are
validated strictly, and they can never hold secrets or switch off the dry
run.

## Requirements

### Requirement: Profile file format
An import profile SHALL be a UTF-8 JSON file whose root object contains `schemaVersion` with the value 1 or 2. A profile with a missing or unsupported `schemaVersion` SHALL be rejected, and the error SHALL name the supported versions. Version 2 SHALL accept everything version 1 accepts, plus the `connection` object.

#### Scenario: Unsupported version
- **WHEN** a profile contains `"schemaVersion": 3`
- **THEN** loading fails and the error states that versions 1 and 2 are supported

#### Scenario: Version 1 profile unchanged
- **WHEN** a version 1 profile that was valid before this change is loaded
- **THEN** it is valid and imports exactly as before

### Requirement: Profile content
A profile MAY contain `siteUrl`, `listName`, `source` (`path`, `format`, `worksheet`, `headerRow`, `delimiter`, `encoding`, `recordPath`), `mapping` and `options` (`culture`, `multiValueDelimiter`, `dateFormats`, `batchSize`, `continueOnError`, `lookupKeyFields`, `duplicateCheckFields`), plus `$schema` for editor support. A version 2 profile MAY also contain `connection`. Every such key SHALL be optional.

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

### Requirement: No secrets in profiles
A profile SHALL NOT contain secrets. A key outside `mapping` and `options.lookupKeyFields` whose name contains `password`, `secret`, `token`, `credential`, `apikey`, `connectionstring` or `certificate` (case-insensitive) SHALL be rejected with a message that secrets belong on the command line. The only exceptions are the keys `certificateThumbprint` and `certificatePath` inside `connection`.

#### Scenario: Client secret in a profile
- **WHEN** a profile contains `"clientSecret": "..."`
- **THEN** loading fails with the secrets message pointing to `/clientSecret`, and the value does not appear in the error

#### Scenario: Source column named Token
- **WHEN** a profile maps the source field `Token` with `"mapping": {"Token": "TokenNumber"}`
- **THEN** the profile is valid

#### Scenario: Certificate password in the connection object
- **WHEN** a version 2 profile contains `"connection": {"certificatePassword": "..."}`
- **THEN** loading fails with the secrets message pointing to `/connection/certificatePassword`, and the value does not appear in the error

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

### Requirement: Connection settings in version 2 profiles
The `connection` object SHALL accept `clientId` (a GUID), `tenant` (a non-empty string such as `contoso.onmicrosoft.com`), `certificateThumbprint` (40 hexadecimal characters), `certificatePath` (a non-empty path) and `deviceLogin` (boolean). Every key SHALL be optional, and unknown keys SHALL be rejected.

#### Scenario: Unattended profile
- **WHEN** a version 2 profile contains `"connection": {"clientId": "00000000-0000-0000-0000-000000000001", "tenant": "contoso.onmicrosoft.com", "certificateThumbprint": "0123456789ABCDEF0123456789ABCDEF01234567"}` and no sign-in settings are given on the command line
- **THEN** the import signs in app-only with that client ID, tenant and certificate, without a prompt

#### Scenario: Invalid client ID
- **WHEN** `connection.clientId` is `my-app`
- **THEN** loading fails and the error points to `/connection/clientId`

### Requirement: Connection settings need version 2
A version 1 profile that contains `connection` SHALL be rejected, and the error SHALL point to `/connection` and state that connection settings need `schemaVersion` 2.

#### Scenario: Connection in a version 1 profile
- **WHEN** a profile with `"schemaVersion": 1` contains `"connection": {"clientId": "00000000-0000-0000-0000-000000000001"}`
- **THEN** loading fails, the error points to `/connection` and names `schemaVersion` 2

### Requirement: One sign-in method per profile
A `connection` object SHALL name at most one sign-in method: `certificateThumbprint`, `certificatePath` or `deviceLogin` set to true. A profile that names more than one SHALL be rejected, and the error SHALL point to `/connection`.

#### Scenario: Thumbprint and certificate file
- **WHEN** `connection` contains both `certificateThumbprint` and `certificatePath`
- **THEN** loading fails and the error points to `/connection` and says that only one sign-in method may be set

### Requirement: Relative certificate paths
A relative `connection.certificatePath` SHALL be resolved against the directory that contains the profile file, not against the current working directory.

#### Scenario: Certificate next to the profile
- **WHEN** `/data/weekly/profile.json` contains `"connection": {"certificatePath": "import.pfx"}` and the import is started from `/home/user`
- **THEN** the certificate file `/data/weekly/import.pfx` is used

### Requirement: Sign-in settings on the command line override the profile
`clientId` and `tenant` from the command line SHALL each override the profile's value. A sign-in method given on the command line (certificate thumbprint, certificate file or device login) SHALL replace the profile's sign-in method entirely. A connection object passed by the caller SHALL make the importer ignore the profile's `connection` settings.

#### Scenario: Device login overrides a profile certificate
- **WHEN** the profile sets `certificateThumbprint` and the command line requests device login
- **THEN** the importer signs in with device login and does not use the certificate

#### Scenario: Existing connection object
- **WHEN** the caller passes a connection object and the profile contains `connection` settings
- **THEN** the passed connection is used and no sign-in with the profile's settings is attempted
