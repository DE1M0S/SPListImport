# Spec Delta

## MODIFIED Requirements

### Requirement: Valid status in a dry run
In a dry run, every record that passes validation SHALL get the status `Valid`, or `Unchanged` if it matches an item that already has its values (`item-update`). No record SHALL get `Created`, `Updated`, `Failed` or `Unknown`.

#### Scenario: Status after a dry run
- **WHEN** a dry run finds 7 records that pass validation
- **THEN** those 7 records have the status `Valid`, and the `Created` count is 0

#### Scenario: Unchanged in a dry run
- **WHEN** an `upsert` dry run has a valid record whose matched item already holds its values
- **THEN** that record has the status `Unchanged`, and the `Updated` count is 0

## ADDED Requirements

### Requirement: Planned writes in a dry run
A dry run SHALL report the write mode and, of the `Valid` records, how many would create an item and how many would update one. Each `Valid` record handed to reporting SHALL carry its planned action (create or update) and, for an update, the matched item's ID.

#### Scenario: Upsert dry run
- **WHEN** an `upsert` dry run has 100 valid records, of which 70 match existing items
- **THEN** the output shows mode `upsert`, 30 to create and 70 to update, and each of the 70 records names its item ID
