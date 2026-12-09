# Spec Delta

## Purpose

Lets a user continue an import that ended with failed or unattempted
records, using the previous run's report, without ever creating an item
twice for a record that was already imported.

## ADDED Requirements

### Requirement: Resume from a previous report
`Import-SPListData` SHALL accept a previous run's report via `-ResumeFrom`. The run SHALL read the same source and target as that report and process only the records the report does not mark as `Created`, `Empty` or `Unknown`.

#### Scenario: Throttled import resumed
- **WHEN** a previous run reported 700 records `Created`, 280 `Failed` and 20 `Valid` (not attempted), and the user runs with `-ResumeFrom` and `-Execute`
- **THEN** only the 300 records that were `Failed` or `Valid` are processed, and none of the 700 is written again

### Requirement: Created records are never re-imported
A record marked `Created` in the previous report SHALL NOT be processed or written in a resumed run, whatever options are given.

#### Scenario: Resume after a complete import
- **WHEN** every record of the previous report is `Created`
- **THEN** the resumed run processes no records and reports that nothing remains to import

### Requirement: Unknown records need explicit verification
Records marked `Unknown` in the previous report SHALL be excluded from a resumed run and listed in its report. They SHALL be included only when the `-IncludeUnknown` switch is given on the command line, stating that the user has verified that their items do not exist. Profiles SHALL NOT be able to set this.

#### Scenario: Unknown records excluded by default
- **WHEN** the previous report has 100 `Unknown` records and the resume runs without `-IncludeUnknown`
- **THEN** those 100 records are not processed and the report lists them as excluded pending verification

#### Scenario: Unknown records included after verification
- **WHEN** the user has checked the list and runs the resume with `-IncludeUnknown`
- **THEN** the 100 records are processed like `Failed` records

### Requirement: Source must be unchanged
A resumed run SHALL verify that the source file's content is identical to the source recorded in the previous report, and SHALL stop before connecting to SharePoint if it differs.

#### Scenario: Source edited after the first run
- **WHEN** the user edits `projects.xlsx` after the first run and then resumes from its report
- **THEN** the resume stops before connecting and explains that the source changed and that corrected data should be imported from the failed-records file instead

### Requirement: Target must match
A resumed run SHALL use the target site and list recorded in the previous report. If a different site or list is given, the run SHALL stop before writing.

#### Scenario: Different list given
- **WHEN** the previous report targets list `Projects` and the resume is started with list `Projects-Archive`
- **THEN** the run stops and names both lists

### Requirement: Resume is a normal run
A resumed run SHALL be a dry run unless `-Execute` is given, SHALL require the same confirmation as any executing run, and SHALL produce its own report that references the previous report.

#### Scenario: Resume dry run
- **WHEN** the user runs `-ResumeFrom` without `-Execute`
- **THEN** no item is created and the report shows which records the resume would write

### Requirement: Re-import of a failed-records file
When the source is a failed-records file written by an earlier run, its metadata columns (`Locator`, `Status`, `IssueCodes`, `IssueMessages`) SHALL NOT be mapped to list fields, and the remaining columns SHALL be imported like any other source.

#### Scenario: Corrected failed records
- **WHEN** a user corrects two rows in a failed-records CSV and imports it into the same list
- **THEN** the metadata columns are ignored, the two records are validated and, with `-Execute`, created
