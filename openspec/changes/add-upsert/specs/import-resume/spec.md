# Spec Delta

## MODIFIED Requirements

### Requirement: Resume from a previous report
`Import-SPListData` SHALL accept a previous run's report via `-ResumeFrom`. The run SHALL read the same source and target as that report, use its write mode and key fields, and process only the records the report does not mark as `Created`, `Updated`, `Unchanged`, `Empty` or `Unknown`.

#### Scenario: Throttled import resumed
- **WHEN** a previous run reported 700 records `Created`, 280 `Failed` and 20 `Valid` (not attempted), and the user runs with `-ResumeFrom` and `-Execute`
- **THEN** only the 300 records that were `Failed` or `Valid` are processed, and none of the 700 is written again

#### Scenario: Upsert resumed
- **WHEN** a previous `upsert` run reported 40 `Updated`, 10 `Unchanged` and 5 `Failed` records
- **THEN** the resumed run is an `upsert` run that processes only the 5 failed records

#### Scenario: Write mode on the command line
- **WHEN** the previous run was an `upsert` run and the resume is started with `-WriteMode insert`
- **THEN** the run stops before connecting and names both write modes

### Requirement: Created records are never re-imported
A record marked `Created`, `Updated` or `Unchanged` in the previous report SHALL NOT be processed or written in a resumed run, whatever options are given.

#### Scenario: Resume after a complete import
- **WHEN** every record of the previous report is `Created`
- **THEN** the resumed run processes no records and reports that nothing remains to import
