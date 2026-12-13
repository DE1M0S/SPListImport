# Spec Delta

## Purpose

Defines how an import changes existing list items: the write modes, the key
fields that match a source record to an existing item, what an update
changes, and the outcomes of matched records.

## ADDED Requirements

### Requirement: Write modes
An import SHALL run in one of three write modes. `insert` (the default) only creates items. `update` only changes existing items. `upsert` changes an item that matches a record, and creates an item for a record that matches none. The mode SHALL come from the `-WriteMode` parameter, else from the profile option `writeMode`, else the default.

#### Scenario: Default mode
- **WHEN** neither the command line nor the profile sets a write mode
- **THEN** the run is an `insert` run and creates a new item for every valid record

#### Scenario: Upsert run
- **WHEN** an `upsert` run has a record whose key matches item 17 and a record whose key matches no item
- **THEN** item 17 is updated and one new item is created

### Requirement: Key fields
`update` and `upsert` SHALL need `keyFields`: one or more target field internal names, which together identify an item. Without `keyFields`, the run SHALL stop before connecting. Each key field SHALL be mapped and of type Text, Number, Integer or single-value Choice; otherwise the run SHALL stop before validating records, naming the field.

#### Scenario: Update without key fields
- **WHEN** `writeMode` is `update` and `keyFields` is not set
- **THEN** the run stops before connecting and states that `update` needs `keyFields`

#### Scenario: Unsupported key field type
- **WHEN** `keyFields` is `["Owner"]` and `Owner` is a User field
- **THEN** the run stops before validating records and names `Owner` and the supported types

#### Scenario: Key fields in insert mode
- **WHEN** `writeMode` is `insert` and `keyFields` is set
- **THEN** the run continues as an insert run and warns that `keyFields` is ignored

### Requirement: Matching records to items
In `update` and `upsert`, validation SHALL look up, for each record, the list items whose values equal the record's converted values in every key field. Text keys SHALL match case-insensitively, as SharePoint compares them. Matching SHALL only read the list.

#### Scenario: Composite key
- **WHEN** `keyFields` is `["Code","Year"]`, the list has items (`P-7`, 2025) and (`P-7`, 2026), and a record has (`p-7`, 2026)
- **THEN** the record matches only the item (`P-7`, 2026)

### Requirement: Key errors
A record SHALL be `Invalid` with `key-value-missing` if a key field is empty, `key-duplicate-in-source` if another record has the same key (naming its locator), and `key-ambiguous` if more than one item matches. In `update` mode, a record that matches no item SHALL be `Invalid` with `key-not-found`.

#### Scenario: Two items match
- **WHEN** two list items have `Code` = `P-7` and `keyFields` is `["Code"]`
- **THEN** a record with `P-7` gets `key-ambiguous` and is not written

#### Scenario: No match in update mode
- **WHEN** an `update` run has a record whose key matches no item
- **THEN** the record gets `key-not-found` and no item is created

#### Scenario: No match in upsert mode
- **WHEN** an `upsert` run has a record whose key matches no item
- **THEN** the record is validated as a new item and created

### Requirement: What an update changes
An update SHALL change only fields that are mapped and have a value in the record. A field whose source value is empty SHALL keep its current value. Fields that are not mapped SHALL keep their values. An update SHALL be a regular update, so that SharePoint records the editor and the modified time and keeps version history.

#### Scenario: Empty cell keeps the value
- **WHEN** a record matches an item whose `Status` is `Open`, and the record's `Status` cell is empty and its `Due` is `2026-03-01`
- **THEN** the item's `Due` becomes 2026-03-01 and its `Status` stays `Open`

### Requirement: Unchanged items are not written
A matched record whose values for every field the update would change already equal the item's values SHALL get the status `Unchanged` during validation and SHALL NOT be written. When equality cannot be decided reliably for a field, the value SHALL count as changed.

#### Scenario: Re-import of an unchanged file
- **WHEN** an `upsert` run imports the same file a second time, against an unchanged list
- **THEN** every record is `Unchanged`, no item is written, and no item's modified time changes

### Requirement: Updated outcome
After writing, an updated record SHALL have the status `Updated` with the item's ID and the internal names of the fields that changed. A failed update SHALL be `Failed` and an update whose outcome cannot be determined SHALL be `Unknown`, as for creates.

#### Scenario: Item updated
- **WHEN** the record from row 4 changes `Status` and `Due` of item 17
- **THEN** that record has status `Updated`, item ID 17 and the changed fields `Status` and `Due`

### Requirement: Concurrent changes are overwritten
An item that someone else changes between validation and the write SHALL be updated with the record's values for the changed fields. The documentation SHALL state this.

#### Scenario: Item edited during the run
- **WHEN** a user edits item 17's `Status` after validation and before the write
- **THEN** the import writes its own `Status` value, and the updates file shows the old value as read during validation
