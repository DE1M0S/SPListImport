# Spec Delta

## MODIFIED Requirements

### Requirement: New items only
An executing `insert` run SHALL create a new list item for each written record and SHALL NOT update, overwrite or delete any existing list item. Updates happen only in the `update` and `upsert` write modes (`item-update`).

#### Scenario: Matching existing item
- **WHEN** an `insert` run's list already contains an item with the title `Alpha` and a valid record also has the title `Alpha`
- **THEN** a new item is created and the existing item is unchanged

### Requirement: Per-record outcome
After writing, every attempted record SHALL have exactly one of the statuses `Created`, with the ID of the new item, `Updated`, with the ID of the changed item, `Failed`, with the error returned for that record, or `Unknown`.

#### Scenario: Item ID recorded
- **WHEN** the record from row 5 is created as item 312
- **THEN** that record has the status `Created` and item ID 312

#### Scenario: Updated item recorded
- **WHEN** the record from row 6 updates item 17
- **THEN** that record has the status `Updated` and item ID 17

### Requirement: Partial batch failure
When a batch fails, the importer SHALL determine for each record of that batch whether its write took effect. Records whose items were created SHALL be `Created` with their IDs, records whose items were updated SHALL be `Updated`. Records known to have failed SHALL be `Failed`. Records whose outcome cannot be determined SHALL be `Unknown`.

#### Scenario: One record of a batch fails
- **WHEN** a batch of 100 records fails because one record exceeds a field's limit on the server
- **THEN** the 99 created records are `Created` with their IDs and the one record is `Failed` with the server's error

#### Scenario: Connection lost during a batch
- **WHEN** the connection drops while a batch is executed and the importer cannot determine which items were created
- **THEN** the records of that batch are `Unknown`, and none of them is counted as created or failed

#### Scenario: Mixed batch in an upsert
- **WHEN** an `upsert` batch holds 40 creates and 60 updates and one update fails on the server
- **THEN** the 40 records are `Created` with their IDs, 59 are `Updated`, and one is `Failed` with the server's error
