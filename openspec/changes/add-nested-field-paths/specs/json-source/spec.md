# Spec Delta

## ADDED Requirements

### Requirement: Nested objects become path fields
A property whose value is an object SHALL NOT itself become a field. Instead, each value inside it, at any depth, SHALL become a field named by its path from the record, unless it lies inside an array. These values SHALL be mapped by the same rules as values at the top of the record: scalars as in "Scalar value mapping", arrays of scalars as lists, null as null. An empty object SHALL deliver no field.

#### Scenario: Nested owner object
- **WHEN** a record contains `"owner":{"mail":"adele@contoso.example.com"}`
- **THEN** the record has the field `owner.mail` = `adele@contoso.example.com`, no field `owner`, and no nested-content warning is shown for `owner`

#### Scenario: Deeper nesting
- **WHEN** a record contains `"owner":{"address":{"city":"Seattle"}}`
- **THEN** the record has the field `owner.address.city` = `Seattle`

#### Scenario: List inside a nested object
- **WHEN** a record contains `"owner":{"tags":["Red","Blue"]}`
- **THEN** the field `owner.tags` is the list `Red`, `Blue`

### Requirement: Arrays of objects are not imported
A property whose value, at any depth, is an array that contains objects or arrays SHALL NOT become a field, and neither SHALL anything inside it. The read statistics SHALL report each such path once, with the number of records it occurred in.

#### Scenario: History entries
- **WHEN** records contain `"history":[{"at":"2026-01-01"}]`
- **THEN** no field `history` or `history.at` is delivered and the read summary warns that `history` was skipped as nested content

#### Scenario: Array of objects at a deeper level
- **WHEN** records contain `"owner":{"mail":"adele@contoso.example.com","roles":[{"name":"Lead"}]}`
- **THEN** the field `owner.mail` is delivered and the read summary warns that `owner.roles` was skipped

### Requirement: Skipped content where other records deliver a field
If a record skips content at a path where other records of the source deliver a field (the same path, or a path below it), that record SHALL get a read issue naming the path, so that no value is dropped silently.

#### Scenario: Value in one record, array of objects in another
- **WHEN** the first record contains `"history":"none"` and the second `"history":[{"at":"2026-01-01"}]`
- **THEN** both records have the field `history`, it is `none` in the first, and the second record has a read issue naming `history`

## MODIFIED Requirements

### Requirement: Field set across records
The fields of a JSON source SHALL be the union of the field names of all its records, including path fields, in order of first occurrence. Within a record, fields SHALL be ordered as their values occur in the document. A record without a given field SHALL deliver null for it.

#### Scenario: Optional property
- **WHEN** only the second of two records has the property `due`
- **THEN** both records have the field `due`, and it is null in the first record

#### Scenario: Object in one record, null in another
- **WHEN** the first record contains `"owner":{"mail":"adele@contoso.example.com"}` and the second `"owner":null`
- **THEN** both records have the fields `owner` and `owner.mail`; the first has `owner` null and `owner.mail` set, the second has both null, and neither record has a read issue

## REMOVED Requirements

### Requirement: Nested content is not imported
**Reason**: Replaced by "Nested objects become path fields" and "Arrays of objects are not imported". Nested objects are now imported as path fields; only arrays of objects or arrays are still skipped.
**Migration**: None needed. Files flattened by hand (for example with `jq`) still import as before. A file that relied on nested objects being ignored now delivers additional source fields, which the dry-run mapping table shows; ignore them with a `$null` mapping if they must not be imported.
