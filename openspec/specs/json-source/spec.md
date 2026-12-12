# json-source Specification

## Purpose

Reads JSON files into records of the neutral source model. It covers which
array holds the records, how JSON values map to neutral values, and how
nested content is handled.

## Requirements

### Requirement: JSON format
The importer SHALL read `.json` files with the JSON source adapter. A file that is not valid JSON SHALL fail the read and report the position of the first error.

#### Scenario: Invalid file
- **WHEN** a `.json` file has a trailing comma after the last array element
- **THEN** reading fails and the error reports where the problem is

### Requirement: Default record selection
Without a record-path option, the document's root value SHALL be an array, and each element of it SHALL be one record. Otherwise reading SHALL fail and suggest the record-path option.

#### Scenario: Top-level array
- **WHEN** the file contains `[{"title":"Alpha"},{"title":"Beta"}]`
- **THEN** two records are delivered

#### Scenario: Root object without option
- **WHEN** the root value is an object and no record path is given
- **THEN** reading fails and suggests the record-path option

### Requirement: Record path option
A record-path option SHALL select the record array by a dot-separated sequence of property names from the root object, for example `export.projects`. If the path does not lead to an array, reading SHALL fail and name the path.

#### Scenario: Records below a wrapper
- **WHEN** the record path is `export.projects` and the file is `{"export":{"meta":{},"projects":[{"title":"Alpha"}]}}`
- **THEN** one record is delivered and `meta` is ignored

### Requirement: Records must be objects
Each element of the record array SHALL be an object. An element that is not an object SHALL produce a record with a read issue, and reading SHALL continue.

#### Scenario: Scalar in the record array
- **WHEN** the record array is `[{"title":"Alpha"}, 42]`
- **THEN** the second record has a read issue stating that an object was expected

### Requirement: Scalar value mapping
A JSON string SHALL become a string, a number a decimal with the exact digits of the source, `true` and `false` booleans, and `null` null. Strings SHALL NOT be converted to dates or numbers. A number outside the decimal range SHALL cause a read issue.

#### Scenario: Date-like string stays text
- **WHEN** a record contains `"due":"2024-03-01T00:00:00Z"`
- **THEN** the field `due` is the string `2024-03-01T00:00:00Z`

#### Scenario: Exact decimal
- **WHEN** a record contains `"budget":12.50`
- **THEN** the field `budget` is the decimal 12.50

### Requirement: Arrays of scalars become lists
A property whose value is an array of strings, numbers or booleans SHALL become a list field, with nulls omitted. An empty array SHALL deliver null.

#### Scenario: Tags
- **WHEN** a record contains `"tags":["Red","Blue"]`
- **THEN** the field `tags` is the list `Red`, `Blue`

### Requirement: Field set across records
The fields of a JSON source SHALL be the union of the field names of all its records, including path fields, in order of first occurrence. Within a record, fields SHALL be ordered as their values occur in the document. A record without a given field SHALL deliver null for it.

#### Scenario: Optional property
- **WHEN** only the second of two records has the property `due`
- **THEN** both records have the field `due`, and it is null in the first record

#### Scenario: Object in one record, null in another
- **WHEN** the first record contains `"owner":{"mail":"adele@contoso.example.com"}` and the second `"owner":null`
- **THEN** both records have the fields `owner` and `owner.mail`; the first has `owner` null and `owner.mail` set, the second has both null, and neither record has a read issue

### Requirement: Duplicate property names
A record object that contains the same property name more than once SHALL get a read issue naming the property.

#### Scenario: Duplicate key
- **WHEN** a record is `{"title":"Alpha","title":"Beta"}`
- **THEN** the record has a read issue naming `title`

### Requirement: JSON locators
JSON record locators SHALL name the file and the record's path in the document in JSON path notation, with a 0-based array index.

#### Scenario: Locator in a report
- **WHEN** the fifth element of `export.projects` in `projects.json` fails validation
- **THEN** its locator shows `projects.json`, `$.export.projects[4]`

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
