# Spec Delta

## MODIFIED Requirements

### Requirement: Result object
Each run SHALL return one result object containing: whether it was a dry run, the write mode, the source, the target site and list, the number of records per outcome status (`Empty`, `Invalid`, `Valid`, `Unchanged`, `Created`, `Updated`, `Failed`, `Unknown`), and the path of the written report.

#### Scenario: Dry-run result
- **WHEN** a dry run reads 10 records, of which 1 is empty and 2 are invalid
- **THEN** the result shows dry run = true, `Empty` 1, `Invalid` 2, `Valid` 7, and `Created` 0

#### Scenario: Update result
- **WHEN** an executing `update` run changes 8 items and finds 2 unchanged
- **THEN** the result shows write mode `update`, `Updated` 8, `Unchanged` 2 and `Created` 0

## ADDED Requirements

### Requirement: Write mode parameters
`Import-SPListData` SHALL accept `-WriteMode` with the values `insert`, `update` and `upsert`, and `-KeyFields` with one or more target field internal names. Like every import option, they SHALL override the profile's `writeMode` and `keyFields`. Any other write mode SHALL be rejected before reading the source.

#### Scenario: Parameter overrides the profile
- **WHEN** the profile sets `writeMode` to `upsert` and the command line sets `-WriteMode update`
- **THEN** the run is an `update` run

#### Scenario: Key fields on the command line
- **WHEN** the profile sets `keyFields` to `["Code"]` and the command line sets `-KeyFields Code, Year`
- **THEN** records are matched on `Code` and `Year`

#### Scenario: Unknown write mode
- **WHEN** the command line sets `-WriteMode merge`
- **THEN** the command fails before reading the source and lists the allowed values
