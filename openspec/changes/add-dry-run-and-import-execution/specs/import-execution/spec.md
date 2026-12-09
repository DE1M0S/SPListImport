# Spec Delta

## Purpose

Defines how valid records become new SharePoint list items: batching,
per-record outcomes with item IDs, the handling of partially failed batches,
and how failed records are kept for correction.

## ADDED Requirements

### Requirement: Only valid records are written
An executing run SHALL attempt to create an item only for records with the status `Valid` after validation. Records with the status `Empty` or `Invalid` SHALL NOT be written.

#### Scenario: Invalid record skipped
- **WHEN** an executing run has 10 records, of which 2 are `Invalid`
- **THEN** at most 8 items are created and the 2 invalid records keep the status `Invalid`

### Requirement: New items only
An executing run SHALL create a new list item for each written record and SHALL NOT update, overwrite or delete any existing list item.

#### Scenario: Matching existing item
- **WHEN** the list already contains an item with the title `Alpha` and a valid record also has the title `Alpha`
- **THEN** a new item is created and the existing item is unchanged

### Requirement: Batched writing
Records SHALL be written in batches of at most `batchSize` records, in source order. `batchSize` SHALL be an integer from 1 to 1000 and default to 100. A value outside that range SHALL fail the run before connecting.

#### Scenario: Batch count
- **WHEN** 250 valid records are written with `batchSize` 100
- **THEN** they are sent in three batches of 100, 100 and 50 records

#### Scenario: Invalid batch size
- **WHEN** `batchSize` is 0
- **THEN** the run fails before connecting and names the allowed range

### Requirement: Per-record outcome
After writing, every attempted record SHALL have exactly one of the statuses `Created`, with the ID of the new item, `Failed`, with the error returned for that record, or `Unknown`.

#### Scenario: Item ID recorded
- **WHEN** the record from row 5 is created as item 312
- **THEN** that record has the status `Created` and item ID 312

### Requirement: Partial batch failure
When a batch fails, the importer SHALL determine for each record of that batch whether its item was created. Records whose items exist SHALL be `Created` with their IDs. Records known to have failed SHALL be `Failed`. Records whose outcome cannot be determined SHALL be `Unknown`.

#### Scenario: One record of a batch fails
- **WHEN** a batch of 100 records fails because one record exceeds a field's limit on the server
- **THEN** the 99 created records are `Created` with their IDs and the one record is `Failed` with the server's error

#### Scenario: Connection lost during a batch
- **WHEN** the connection drops while a batch is executed and the importer cannot determine which items were created
- **THEN** the records of that batch are `Unknown`, and none of them is counted as created or failed

### Requirement: Unknown outcomes are never retried automatically
Records with the status `Unknown` SHALL NOT be written again within the same run. The run summary SHALL state the number of `Unknown` records and that they must be checked in the list before any re-import.

#### Scenario: Summary warns about unknown records
- **WHEN** a run ends with 100 `Unknown` records
- **THEN** the summary states 100 unknown records and that they must be verified before re-importing

### Requirement: Continue on error
When `continueOnError` is true (the default), a failed record or batch SHALL NOT stop the run. When it is false, the run SHALL stop writing after the first batch that contains a `Failed` or `Unknown` record. Records not yet attempted SHALL keep the status `Valid`.

#### Scenario: Stop on first failure
- **WHEN** `continueOnError` is false, `batchSize` is 10, and the second of five batches contains a failed record
- **THEN** batches 3 to 5 are not sent, and their 30 records remain `Valid`

### Requirement: Failed records file
After an executing run with at least one `Failed` or `Unknown` record, the importer SHALL write a separate CSV file containing, for each such record, its locator, status, issue codes and messages, and its original source field values.

#### Scenario: Failed records saved
- **WHEN** an executing run ends with 2 `Failed` records and 0 `Unknown` records
- **THEN** a failed-records CSV file is written with exactly those 2 records and their original values, and its path is in the result object

#### Scenario: No failures
- **WHEN** an executing run creates all valid records
- **THEN** no failed-records file is written
