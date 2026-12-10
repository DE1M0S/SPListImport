# Spec Delta

## Purpose

Decides, before anything is written, which records can be imported. Each
record gets a complete list of issues. Record-level and list-level
constraints of the target list are enforced up front.

## ADDED Requirements

### Requirement: Validation before any write
All candidate records SHALL be validated completely before the first item is written. A dry run and a real import SHALL apply the same validation and reach the same result for the same input and list state.

#### Scenario: Invalid last record
- **WHEN** a real import has 1,000 records and only the last one is invalid
- **THEN** that record is found invalid before any item is written

### Requirement: Complete issue list per record
Validation SHALL collect every issue of a record, including source read issues, conversion and resolution issues and the checks of this capability, rather than stopping at the first. Each record SHALL end with the status `Valid` if it has no issue of severity `Error`, and `Invalid` otherwise. Empty records keep the status `Empty`.

#### Scenario: Two problems in one record
- **WHEN** a record has an invalid date and a missing required value
- **THEN** both issues are reported for that record and its status is `Invalid`

#### Scenario: Warnings only
- **WHEN** a record has only the warning `choice-fill-in`
- **THEN** its status is `Valid`

### Requirement: Mapped fields must be writable
If a source column is mapped to a field that is read-only, computed, calculated or otherwise not writable, the import SHALL stop before record validation with an error that names the field.

#### Scenario: Calculated field mapped by hand
- **WHEN** a manual mapping targets the calculated field `Total`
- **THEN** the import stops before validating records and the error names `Total`

### Requirement: Required fields must be mapped
If a required field without a default value is not mapped, a real import SHALL stop before writing with an error that names the field. A dry run SHALL continue, as column-mapping defines, and every non-empty record SHALL get the error `required-value-missing` for that field, so that the dry run shows the records a real import could not write.

#### Scenario: Unmapped required field
- **WHEN** the field `Title` is required, has no default value, and no column maps to it
- **THEN** a real import stops and the error names `Title`

#### Scenario: Unmapped required field in a dry run
- **WHEN** a dry run has the same mapping
- **THEN** every non-empty record gets `required-value-missing` for `Title` and is `Invalid`

### Requirement: Required values
A record with no value for a mapped required field SHALL get the error `required-value-missing`, unless the field has a default value. In that case, the default value applies and no issue is raised.

#### Scenario: Empty required cell
- **WHEN** the required field `Title` has no default value and a record's value for it is null
- **THEN** the record gets the error `required-value-missing`

#### Scenario: Required field with default
- **WHEN** the required field `Status` has the default `New` and a record's value for it is null
- **THEN** the record is valid and the item gets `New`

### Requirement: Maximum text length
A value for a Text field longer than the field's maximum length, and a fill-in value for a Choice field longer than 255 characters, SHALL cause the error `text-too-long`, stating the maximum and the actual length.

#### Scenario: Title over the limit
- **WHEN** a Text field allows 50 characters and the value has 60
- **THEN** the record gets the error `text-too-long` stating 50 and 60

### Requirement: Number range
A value for a Number, Integer or Currency field below the field's minimum or above its maximum SHALL cause the error `number-out-of-range`, stating the allowed range.

#### Scenario: Negative quantity
- **WHEN** a Number field has the minimum 0 and the value is -3
- **THEN** the record gets the error `number-out-of-range`

### Requirement: Unique values within the source
For a field that enforces unique values, every record whose converted value equals that of another record in the same import SHALL get the error `unique-duplicate-in-source`, naming the locators of the other records.

#### Scenario: Same code twice
- **WHEN** the unique field `Code` has the value `P-7` in rows 4 and 9
- **THEN** both records get `unique-duplicate-in-source`, each naming the other row

### Requirement: Unique values against the list
For a field that enforces unique values, a record whose converted value already exists in the target list SHALL get the error `unique-exists-in-list`. This check SHALL be performed during validation.

#### Scenario: Existing code
- **WHEN** the list already has an item with `Code` = `P-7` and a record has `P-7`
- **THEN** the record gets `unique-exists-in-list` in the dry run, before any write

### Requirement: Opt-in duplicate detection
If `duplicateCheckFields` lists target fields, a record whose converted values for all those fields equal those of an existing list item or of another record SHALL get the warning `possible-duplicate`. Without the option, no duplicate check SHALL be performed.

#### Scenario: Re-import of the same file
- **WHEN** `duplicateCheckFields` is `["Title","DueDate"]` and the file was already imported once
- **THEN** every record gets the warning `possible-duplicate`, and the dry run shows how many

#### Scenario: Option not set
- **WHEN** `duplicateCheckFields` is not set
- **THEN** no record gets `possible-duplicate`, even if identical items exist

### Requirement: Validation only reads the target list
Validation SHALL NOT create, change or delete anything in SharePoint.

#### Scenario: Dry run against a list
- **WHEN** a dry run with unique-value and duplicate checks completes
- **THEN** the target list's items and their modification times are unchanged
