# Spec Delta

## Purpose

Defines how an import is simulated: every step up to and including
validation runs against the real source and target schema, nothing in
SharePoint is changed, and the user sees exactly what a real import would do.

## ADDED Requirements

### Requirement: Dry run runs all stages up to validation
A dry run SHALL read the source, discover the target schema, map fields, convert values and validate every record, exactly as an executing run would, and SHALL then skip the write stage.

#### Scenario: Conversion errors found in a dry run
- **WHEN** a dry run reads a record whose `Due` value cannot be converted to the target DateTime field
- **THEN** that record is reported as `Invalid` with the conversion error, just as an executing run would report it

### Requirement: Dry run changes nothing
A dry run SHALL NOT send any request that creates, updates or deletes anything in SharePoint, including list items, fields, lists, site users and term store entries. Read requests SHALL be allowed.

#### Scenario: No write calls
- **WHEN** a dry run processes 100 valid records whose person fields reference users not yet known to the site
- **THEN** no list item is created, no user is added to the site, and the affected values are reported as they would be resolved

### Requirement: Valid status in a dry run
In a dry run, every record that passes validation SHALL get the status `Valid`. No record SHALL get `Created`, `Failed` or `Unknown`.

#### Scenario: Status after a dry run
- **WHEN** a dry run finds 7 records that pass validation
- **THEN** those 7 records have the status `Valid`, and the `Created` count is 0

### Requirement: Dry run output
A dry run SHALL report: the number of source records, valid records and invalid records; the field mapping that was used; and all errors and warnings, each with the record's locator. The run output handed to reporting SHALL hold the converted value of each mapped field for each record; the console SHALL show these values only when the user opts in to including values (`import-reporting`, "No source values by default").

#### Scenario: Converted values shown
- **WHEN** a dry run with values opted in maps source column `Amount` with value `1.234,50` and culture `de-DE` to a Number field
- **THEN** the output shows the mapping `Amount` → the field and the converted value 1234.5 for that record

#### Scenario: Converted values not shown by default
- **WHEN** the same dry run runs without the values opt-in
- **THEN** the console shows the counts, the mapping and the issues, but no converted values

### Requirement: Same result as an executing run
For the same source, target schema and options, a dry run SHALL assign `Invalid` to exactly the records an executing run would refuse to write, with the same issues.

#### Scenario: Dry run predicts the import
- **WHEN** a dry run reports records 3 and 9 as invalid, and the same import is then run with `-Execute` against an unchanged list
- **THEN** the executing run also reports exactly records 3 and 9 as invalid and does not attempt to write them
