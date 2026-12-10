# Spec Delta

## Purpose

Makes every import run traceable. Each run produces a report that states,
for every source record, what happened to it, and that people,
`import-resume` and other tools can read, without exposing secrets or
unnecessary personal data.

## ADDED Requirements

### Requirement: Report for every run
Every run of `Import-SPListData` that has started reading the source SHALL write a report, whether it is a dry run or a real import, and whether it completes or aborts. The report SHALL state the run status `Completed` or `Aborted`, and for an aborted run, the reason.

#### Scenario: Dry run report
- **WHEN** a dry run completes
- **THEN** a report is written with mode `DryRun` and run status `Completed`

#### Scenario: Aborted run
- **WHEN** a real import aborts after 3 of 5 batches because the connection is lost
- **THEN** a report is written with run status `Aborted`, the reason, the outcomes of the records processed so far, and the number of records not processed

### Requirement: Run identification
Each run SHALL get a unique run ID, made of the UTC start time and a random suffix, for example `20261209T143012Z-7f3a`. Every report file of the run SHALL contain the run ID in its name, and an existing file SHALL never be overwritten.

#### Scenario: Two runs in the same second
- **WHEN** two runs start within the same second in the same report directory
- **THEN** they get different run IDs and neither overwrites the other's files

### Requirement: Run metadata
The report SHALL contain the run ID, start and end time in UTC (ISO 8601), the mode (`DryRun` or `Execute`), the run status, the tool version, the source file name and its SHA-256 hash, the target site URL, the target list, and the effective import options.

#### Scenario: Metadata of a real import
- **WHEN** `projects.xlsx` is imported into list `Projects` on `https://contoso.sharepoint.com/sites/pmo`
- **THEN** the report shows these values, the hash of `projects.xlsx`, mode `Execute`, and start and end times in UTC

### Requirement: Outcome counts
The report SHALL contain the number of records read and the number of records per outcome status (`Empty`, `Invalid`, `Valid`, `Created`, `Failed`, `Unknown`), plus the number of records not processed. The counts SHALL add up to the records read.

#### Scenario: Counts of a mixed run
- **WHEN** a real import reads 100 records, of which 2 are empty, 5 invalid, 90 created, 2 failed and 1 has an unknown outcome
- **THEN** the report shows read 100, Empty 2, Invalid 5, Created 90, Failed 2, Unknown 1, not processed 0

### Requirement: Record entries
The report SHALL contain one entry per non-empty record, with the record's source locator, its outcome status, the SharePoint item ID if the status is `Created`, and all of its issues. Each issue SHALL have severity (`Error` or `Warning`), a stable code, the field name if field-related, and a message.

#### Scenario: Created record
- **WHEN** the record from worksheet `Import`, row 17 is created as item 342
- **THEN** its entry shows the locator for row 17, status `Created` and item ID 342

#### Scenario: Invalid record
- **WHEN** the record from line 12 of `contacts.csv` has an error with the code `choice-value-not-allowed` on field `Status`
- **THEN** its entry shows status `Invalid` and that issue with severity `Error`, code `choice-value-not-allowed` and field `Status`

### Requirement: Unknown outcomes are explicit
A record whose outcome could not be determined after a write attempt SHALL have status `Unknown`, never `Failed` or `Created`, and the report SHALL state that the record may or may not exist in the list.

#### Scenario: Batch response lost
- **WHEN** a batch request times out and the importer cannot determine which of its items were created
- **THEN** those records have status `Unknown`, and the report summary warns that they need checking before any retry

### Requirement: JSON report
Every run SHALL write a JSON report that contains all run metadata, counts, record entries and issues. It SHALL contain a `reportVersion` and SHALL conform to the JSON Schema shipped with the tool for that version.

#### Scenario: Schema conformance
- **WHEN** any run writes its JSON report
- **THEN** the file validates against `schemas/import-report.schema.json` for its `reportVersion`

### Requirement: CSV reports
Every run SHALL write a records CSV (one row per record entry: run ID, locator, status, item ID, issue codes, first error message), an issues CSV (one row per issue: run ID, locator, severity, code, field, message), and, if any record has status `Failed` or `Unknown`, a CSV that lists only those records. That CSV is the failed-records file of `import-execution`, named with the run ID like the other report files.

#### Scenario: Failed records listed separately
- **WHEN** a real import ends with 2 `Failed` and 1 `Unknown` record
- **THEN** a separate CSV lists exactly those 3 records with their locators and statuses

#### Scenario: Opening in Excel
- **WHEN** a user opens the records CSV in Excel
- **THEN** it is UTF-8 with a byte-order mark and comma-delimited, with a header row

### Requirement: XLSX report on request
When the user requests the XLSX report (the `-XlsxReport` switch), the run SHALL additionally write a workbook with a summary sheet (metadata and counts), a records sheet and an issues sheet, each with a header row and filters enabled.

#### Scenario: XLSX requested
- **WHEN** an import is run with `-XlsxReport`
- **THEN** a workbook with the sheets `Summary`, `Records` and `Issues` is written next to the JSON and CSV reports

### Requirement: No source values by default
By default, reports and log output SHALL NOT contain source field values or converted values. Issue messages SHALL describe the problem without quoting the value. Only when the user opts in to including values SHALL each issue carry the offending field's source value, and a dry run show the converted values. The failed-records file is the one exception (next requirement).

#### Scenario: Default invalid e-mail
- **WHEN** a User field value cannot be resolved and values are not opted in
- **THEN** the issue says that the user could not be resolved, without the e-mail address

#### Scenario: Values opted in
- **WHEN** the same import runs with values opted in
- **THEN** the issue additionally carries the source value of that field

### Requirement: Failed-records file holds source values
The failed-records file of `import-execution` exists to correct and re-import the failed records. It SHALL contain their original source values whether or not values are opted in, and it SHALL be written only after a real import with `Failed` or `Unknown` records.

#### Scenario: Failed-records file
- **WHEN** a real import ends with a `Failed` record and values are not opted in
- **THEN** the other report files contain no source values, and the failed-records file contains that record's original source values

### Requirement: No secrets in reports and logs
Reports and log output SHALL NOT contain passwords, client secrets, access tokens, certificate private keys or connection strings. The effective options in the report SHALL include the authentication method name only.

#### Scenario: App-only connection
- **WHEN** an import runs with an app registration and certificate
- **THEN** the report records the authentication method, but no secret, token or key material

### Requirement: Report location
Reports SHALL be written to the report directory given by the user, or to a `reports` directory in the current working directory by default. The directory SHALL be created if missing, and the console SHALL show the paths of the written report files at the end of the run.

#### Scenario: Default location
- **WHEN** no report directory is given
- **THEN** the report files are written to `./reports/` and their paths are printed

### Requirement: Logging through PowerShell streams
Progress and diagnostic messages SHALL be written only to the standard PowerShell streams (Information for the run summary, Verbose for per-batch detail, Warning, Error), so that users can redirect or suppress them with standard PowerShell means.

#### Scenario: Quiet run
- **WHEN** a user runs the import with `-InformationAction SilentlyContinue`
- **THEN** no summary is printed to the console, and the report is still written
