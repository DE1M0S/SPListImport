# Spec Delta

## MODIFIED Requirements

### Requirement: Outcome counts
The report SHALL contain the write mode, the number of records read and the number of records per outcome status (`Empty`, `Invalid`, `Valid`, `Unchanged`, `Created`, `Updated`, `Failed`, `Unknown`), plus the number of records not processed. The counts SHALL add up to the records read.

#### Scenario: Counts of a mixed run
- **WHEN** a real import reads 100 records, of which 2 are empty, 5 invalid, 90 created, 2 failed and 1 has an unknown outcome
- **THEN** the report shows read 100, Empty 2, Invalid 5, Created 90, Failed 2, Unknown 1, not processed 0

#### Scenario: Counts of an upsert
- **WHEN** an `upsert` run reads 50 records, of which 10 are unchanged, 15 created and 25 updated
- **THEN** the report shows mode `upsert`, read 50, Unchanged 10, Created 15, Updated 25

### Requirement: Record entries
The report SHALL contain one entry per non-empty record, with its source locator, its outcome status, the SharePoint item ID if the status is `Created`, `Updated` or `Unchanged`, the internal names of the changed fields if `Updated`, and all of its issues. Each issue SHALL have severity (`Error` or `Warning`), a stable code, the field name if field-related, and a message.

#### Scenario: Created record
- **WHEN** the record from worksheet `Import`, row 17 is created as item 342
- **THEN** its entry shows the locator for row 17, status `Created` and item ID 342

#### Scenario: Invalid record
- **WHEN** the record from line 12 of `contacts.csv` has an error with the code `choice-value-not-allowed` on field `Status`
- **THEN** its entry shows status `Invalid` and that issue with severity `Error`, code `choice-value-not-allowed` and field `Status`

#### Scenario: Updated record
- **WHEN** the record from row 4 changes `Status` and `Due` of item 17
- **THEN** its entry shows status `Updated`, item ID 17 and the changed fields `Status` and `Due`, without their values

### Requirement: No source values by default
By default, reports and log output SHALL NOT contain source field values or converted values. Issue messages SHALL describe the problem without quoting the value. Only when the user opts in to including values SHALL each issue carry the offending field's source value, and a dry run show the converted values. The failed-records file and the updates file are the only exceptions.

#### Scenario: Default invalid e-mail
- **WHEN** a User field value cannot be resolved and values are not opted in
- **THEN** the issue says that the user could not be resolved, without the e-mail address

#### Scenario: Values opted in
- **WHEN** the same import runs with values opted in
- **THEN** the issue additionally carries the source value of that field

## ADDED Requirements

### Requirement: Updates file holds old and new values
After an executing run with at least one `Updated` record, the importer SHALL write an updates CSV, named with the run ID like the other report files, with one row per changed field: run ID, locator, item ID, field internal name, old value as read during validation, and new value. It SHALL be written whether or not values are opted in, so that the changes can be undone by hand.

#### Scenario: Updates file
- **WHEN** a real import updates `Status` of item 17 from `Open` to `Done` and values are not opted in
- **THEN** the updates CSV has a row with item 17, `Status`, `Open` and `Done`, and the other report files contain neither value

#### Scenario: Nothing updated
- **WHEN** an executing `upsert` run only creates items
- **THEN** no updates file is written
