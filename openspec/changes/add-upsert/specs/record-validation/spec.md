# Spec Delta

## MODIFIED Requirements

### Requirement: Required fields must be mapped
If a required field without a default value is not mapped, an `insert` run SHALL stop before writing with an error that names the field; a dry run SHALL continue, as column-mapping defines, and every non-empty record SHALL get `required-value-missing` for that field. In `upsert`, only records that match no item SHALL get that error. In `update`, the rule SHALL NOT apply.

#### Scenario: Unmapped required field
- **WHEN** the field `Title` is required, has no default value, and no column maps to it
- **THEN** a real import stops and the error names `Title`

#### Scenario: Unmapped required field in a dry run
- **WHEN** a dry run has the same mapping
- **THEN** every non-empty record gets `required-value-missing` for `Title` and is `Invalid`

#### Scenario: Unmapped required field in an update
- **WHEN** an `update` run maps only `Code` and `Status`, and the required field `Title` is not mapped
- **THEN** the run continues, and the matched items keep their `Title`

#### Scenario: Unmapped required field in an upsert
- **WHEN** an `upsert` run has the same mapping, one record matches an item and one matches none
- **THEN** the matching record is valid, and the other gets `required-value-missing` for `Title`

### Requirement: Required values
A record with no value for a mapped required field SHALL get the error `required-value-missing`, unless the field has a default value, in which case the default applies and no issue is raised. A record that will update an existing item SHALL NOT get this error: the empty value keeps the item's current value (`item-update`).

#### Scenario: Empty required cell
- **WHEN** the required field `Title` has no default value and a record's value for it is null
- **THEN** the record gets the error `required-value-missing`

#### Scenario: Required field with default
- **WHEN** the required field `Status` has the default `New` and a record's value for it is null
- **THEN** the record is valid and the item gets `New`

#### Scenario: Empty required cell in an update
- **WHEN** an `update` run's record has an empty `Title` and matches an item with the title `Alpha`
- **THEN** the record is valid and the item keeps the title `Alpha`

### Requirement: Unique values against the list
For a field that enforces unique values, a record whose converted value already exists in the target list SHALL get the error `unique-exists-in-list`, unless the only item holding that value is the item the record updates. This check SHALL be performed during validation.

#### Scenario: Existing code
- **WHEN** the list already has an item with `Code` = `P-7` and a record has `P-7`
- **THEN** the record gets `unique-exists-in-list` in the dry run, before any write

#### Scenario: Value held by the matched item
- **WHEN** an `upsert` run's record matches item 17 by `Code` = `P-7`, and `Code` is unique
- **THEN** the record does not get `unique-exists-in-list`
