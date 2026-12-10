# Spec Delta

## Purpose

States the safety and data-integrity guarantees every import gives, in a
form that tests can verify, so that no stage or later change can weaken them
unnoticed.

## ADDED Requirements

### Requirement: Insert only
An import SHALL change list content only by creating new items in the target list. It SHALL NOT update or delete any list item, and SHALL NOT create, change or delete lists, fields, content types or views.

#### Scenario: Field missing in the list
- **WHEN** a source column has no matching field in the target list
- **THEN** the importer reports the column as unmapped and does not create a field

#### Scenario: No update or delete calls
- **WHEN** an executing run completes
- **THEN** the only list item write operation it performed was creating items

### Requirement: User registration side effect
In an executing run, setting a person field MAY cause SharePoint to add the referenced user to the site's user list. This SHALL be the only change outside list items, SHALL NOT happen in a dry run, and the report SHALL list the users that were added.

#### Scenario: New user on the site
- **WHEN** an executing run sets a person field to `adele.vance@example.com`, who has never been used on the site
- **THEN** the item is created and the report lists that user as added to the site

### Requirement: Explicit execution
A real import SHALL require the `-Execute` switch on the command line. An import profile SHALL NOT be able to enable a real import, and a profile key that attempts to (such as `dryRun` or `execute`) SHALL be rejected.

#### Scenario: Profile tries to disable the dry run
- **WHEN** a profile contains `"dryRun": false`
- **THEN** the profile is rejected with a message that a real import requires `-Execute`

### Requirement: Confirmation before writing
An executing run SHALL ask for confirmation, showing the target site, the target list and the number of records to be created, before the first write. If the user declines, nothing SHALL be written. Confirmation SHALL be suppressible with `-Confirm:$false`.

#### Scenario: User declines
- **WHEN** an executing run asks to create 120 items in list `Projects` and the user answers no
- **THEN** no item is created and the result shows the run as not executed

#### Scenario: Automation
- **WHEN** the command runs with `-Execute -Confirm:$false`
- **THEN** no prompt appears and the valid records are written

### Requirement: Validation before writing
No item SHALL be written until every record of the run has been validated. A record that failed validation SHALL never be written.

#### Scenario: Error in the last record
- **WHEN** the last of 1000 records is invalid
- **THEN** that is known before the first item is created, and only the 999 valid records are written

### Requirement: No secrets in profiles, logs or reports
Import profiles, logs and reports SHALL NOT contain passwords, access tokens, client secrets or certificate private keys. A profile containing a key that names such a secret SHALL be rejected without echoing the value.

#### Scenario: Secret in a profile
- **WHEN** a profile contains the key `clientSecret`
- **THEN** the profile is rejected, the message names the key, and the value appears nowhere in the output or log

### Requirement: Minimal personal data in logs
Issue messages and logs SHALL identify a problem by locator, field name and issue code. They SHALL include a source value only when it is needed to understand the problem and SHALL never include values of fields that the problem does not concern.

#### Scenario: Unknown user
- **WHEN** the person value in row 12 cannot be resolved
- **THEN** the log entry names row 12, the field and the issue code, and does not include the other fields of that record

### Requirement: Duplicate awareness on re-runs
Before an executing run writes into a list that already contains items, the user SHALL be able to have the run detect records that would duplicate existing items. A re-run of the same source SHALL never create duplicates without that detection having been available.

#### Scenario: Same file imported twice
- **WHEN** a user re-runs an import of a file that was already imported, with duplicate detection enabled
- **THEN** the records matching existing items are reported as potential duplicates before anything is written

### Requirement: Out-of-scope targets refused
The importer SHALL refuse a target that is a document library, and SHALL refuse to import attachments, with a message that these are not supported.

#### Scenario: Document library as target
- **WHEN** the target list is a document library
- **THEN** the run stops when the target list is read, before any record is converted, validated or written, and states that document libraries are not supported

#### Scenario: Source column mapped to attachments
- **WHEN** a source column is mapped to the `Attachments` field
- **THEN** the run stops with a message that attachments are not supported

#### Scenario: Source column named like attachments
- **WHEN** a source column is named `Attachments` and has no explicit mapping
- **THEN** the column is not imported, and the warning says that attachments are not supported

### Requirement: Integration test proves existing items are unchanged
The integration test suite SHALL include a test that takes a snapshot of every existing item of the test list (ID, modified time, all field values), runs an executing import, and asserts that every snapshot item is unchanged and that only new IDs were added.

#### Scenario: Snapshot comparison
- **WHEN** the integration test imports 20 records into a test list that already has 5 items
- **THEN** the 5 items are identical to their snapshot and exactly 20 new item IDs exist
