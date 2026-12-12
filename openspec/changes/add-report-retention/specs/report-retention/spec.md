# Spec Delta

## Purpose

Removes earlier runs' report files from the report directory, on request
only, so that recurring imports do not accumulate reports, and source
values in them, without limit.

## ADDED Requirements

### Requirement: Retention is opt-in
The importer SHALL remove report files only when a retention rule is set: a maximum age in days, a number of runs to keep, or both. Each value SHALL be an integer of at least 1. Without a rule, no report file SHALL be removed.

#### Scenario: No retention rule
- **WHEN** a run ends and no retention rule is set
- **THEN** every earlier report file in the report directory is still there

#### Scenario: Invalid value
- **WHEN** the number of runs to keep is set to 0
- **THEN** the import fails before connecting to SharePoint and the error states that the value must be at least 1

### Requirement: Selection by age and by count
A run SHALL be identified by its run ID, and its start time read from the run ID. With a maximum age of N days, a run that started more than N days before the current run SHALL be removed. With N runs to keep, only the N newest runs, the current one included, SHALL be kept. With both rules, a run SHALL be removed if either rule selects it.

#### Scenario: Older than 30 days
- **WHEN** the maximum age is 30 days and the report directory holds runs that started 10, 31 and 45 days before the current run
- **THEN** the runs from 31 and 45 days ago are removed and the run from 10 days ago is kept

#### Scenario: Keep the last 3 runs
- **WHEN** 3 runs are to be kept and the report directory holds 5 earlier runs
- **THEN** the current run and the 2 newest earlier runs are kept, and the 3 oldest are removed

#### Scenario: Both rules
- **WHEN** the maximum age is 30 days, 10 runs are to be kept, and the directory holds 4 earlier runs from 2, 3, 40 and 50 days ago
- **THEN** the runs from 40 and 50 days ago are removed

### Requirement: Only complete runs in the report directory
Retention SHALL remove all files of a selected run, and only files named `<runId>.<kind>` with a valid run ID directly in the report directory. Files with other names and subdirectories SHALL NOT be touched.

#### Scenario: Unrelated files
- **WHEN** the report directory contains `notes.txt`, a subdirectory `archive/` with old reports in it, and an old run with the files `20250101T080000Z-1a2b.report.json` and `20250101T080000Z-1a2b.records.csv`
- **THEN** both files of the old run are removed, and `notes.txt` and `archive/` with its content are unchanged

### Requirement: Protected runs
The current run SHALL NOT be removed. When the run resumes an earlier run, the resumed run SHALL NOT be removed either.

#### Scenario: Resumed run is old
- **WHEN** a run resumes from a report that is 40 days old and the maximum age is 30 days
- **THEN** the resumed run's files are kept and other runs older than 30 days are removed

### Requirement: Cleanup after the run's own reports
Retention SHALL run at the end of every run, dry run or real import, after the run's own report files are written, and SHALL NOT contact SharePoint.

#### Scenario: Dry run with retention
- **WHEN** a dry run with a maximum age of 30 days ends
- **THEN** its own report files are written first, and then runs older than 30 days are removed

### Requirement: What-if and failures
With `-WhatIf`, retention SHALL list the runs it would remove and remove nothing. A file that cannot be removed SHALL produce a warning naming the file, and SHALL NOT change the run's status or result.

#### Scenario: What-if
- **WHEN** a run with `-WhatIf` and a maximum age of 30 days ends and two runs are older
- **THEN** the output names those two runs and their files are still there

#### Scenario: Locked file
- **WHEN** one file of a selected run cannot be removed
- **THEN** a warning names that file, the other selected files are removed, and the run's status is unchanged

### Requirement: Retention is reported
At the end of the run, the console SHALL show how many runs and files retention removed, or would remove with `-WhatIf`.

#### Scenario: Summary line
- **WHEN** retention removes 2 runs with 5 files in total
- **THEN** the run summary states that 2 earlier runs (5 files) were removed from the report directory
