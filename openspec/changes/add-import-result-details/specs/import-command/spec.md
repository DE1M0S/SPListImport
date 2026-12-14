# Spec Delta

## ADDED Requirements

### Requirement: Detailed result on request
When `Import-SPListData` is called with `-IncludeDetails`, the result object SHALL additionally contain the mapping (every source field with its target or none and how the target was chosen, plus writable target fields without a source field), the mapping issues, the writable fields of the target list, and the records. Without the switch, the result object SHALL contain none of these.

#### Scenario: Dry run with details
- **WHEN** the user runs a dry run of `projects.csv` with the columns `Title`, `Budget` and `Notes` into the list `Projects` with `-IncludeDetails`, and `Notes` matches no field
- **THEN** the result's mapping lists `Title` and `Budget` with their target fields, lists `Notes` with no target, and the result lists the writable fields of `Projects`

#### Scenario: No switch
- **WHEN** the user runs the same dry run without `-IncludeDetails`
- **THEN** the result object has no mapping, mapping issues, target fields or records

#### Scenario: Real import with details
- **WHEN** an executing run with `-IncludeDetails` creates 8 items and 2 records fail
- **THEN** the result's records show 8 records `Created` with their item IDs and 2 records `Failed` with their issues

### Requirement: Records in the detailed result
The records of a detailed result SHALL be in source order, one per record the run processed. Each SHALL contain the record's locator, its status, its planned or performed action and item ID where there is one, the names of changed fields for an update, its converted values by target field, and its issues.

#### Scenario: Invalid record
- **WHEN** a dry run with `-IncludeDetails` finds that row 7 of `projects.csv` has the budget `abc` for a Number field
- **THEN** the record for row 7 has the status `Invalid`, its locator names row 7, and its issues name the field `Budget`

#### Scenario: Planned update
- **WHEN** an `upsert` dry run with `-IncludeDetails` matches row 3 to item 57 and the status would change
- **THEN** the record for row 3 has the status `Valid`, the action `Update`, the item ID 57 and the changed field `Status`

### Requirement: Detailed result is not persisted
`-IncludeDetails` SHALL only change the returned object. It SHALL NOT be an import profile option, and it SHALL NOT add converted values to the report, the log or any other file. Converted values in the returned records SHALL NOT depend on `-IncludeValuesInReport`.

#### Scenario: Values stay out of the report
- **WHEN** the user runs a dry run with `-IncludeDetails` and without `-IncludeValuesInReport`
- **THEN** the returned records contain the converted values and the report contains none

#### Scenario: Profile cannot set it
- **WHEN** a profile contains `"includeDetails": true` under `options`
- **THEN** the profile is rejected as invalid, as for any unknown option
