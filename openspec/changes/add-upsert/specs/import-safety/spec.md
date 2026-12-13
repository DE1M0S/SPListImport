# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Insert only`
- TO: `### Requirement: Writes limited to the write mode`

## MODIFIED Requirements

### Requirement: Writes limited to the write mode
An import SHALL change list content only as its write mode allows (`item-update`): `insert` only creates items, `update` only changes existing items, `upsert` does both. No write mode SHALL delete any list item, and no import SHALL create, change or delete lists, fields, content types or views.

#### Scenario: Field missing in the list
- **WHEN** a source column has no matching field in the target list
- **THEN** the importer reports the column as unmapped and does not create a field

#### Scenario: No update or delete calls
- **WHEN** an executing `insert` run completes
- **THEN** the only list item write operation it performed was creating items

#### Scenario: Update run creates nothing
- **WHEN** an executing `update` run completes
- **THEN** it created no item and deleted no item

### Requirement: Confirmation before writing
An executing run SHALL ask for confirmation before the first write, showing the target site, the target list, the write mode and the number of items to be created and to be updated. If the user declines, nothing SHALL be written. Confirmation SHALL be suppressible with `-Confirm:$false`.

#### Scenario: User declines
- **WHEN** an executing run asks to create 120 items in list `Projects` and the user answers no
- **THEN** no item is created and the result shows the run as not executed

#### Scenario: Automation
- **WHEN** the command runs with `-Execute -Confirm:$false`
- **THEN** no prompt appears and the valid records are written

#### Scenario: Upsert confirmation
- **WHEN** an executing `upsert` run has 30 records to create, 70 to update and 20 unchanged
- **THEN** the prompt names mode `upsert`, 30 items to create and 70 to update

### Requirement: Integration test proves existing items are unchanged
The integration test suite SHALL include a test that takes a snapshot of every existing item of the test list (ID, modified time, all field values), runs an executing import, and asserts that every snapshot item is unchanged and that only new IDs were added. For `update` and `upsert`, a test SHALL assert that unmatched items are unchanged and matched items changed only in mapped fields with values.

#### Scenario: Snapshot comparison
- **WHEN** the integration test imports 20 records into a test list that already has 5 items
- **THEN** the 5 items are identical to their snapshot and exactly 20 new item IDs exist

#### Scenario: Snapshot comparison for an upsert
- **WHEN** the integration test upserts 3 records into a test list with 5 items, 2 records matching items and 1 matching none
- **THEN** the 3 unmatched items are identical to their snapshot, the 2 matched items differ only in mapped fields with values, and exactly 1 new item ID exists
