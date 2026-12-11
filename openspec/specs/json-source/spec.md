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

### Requirement: Nested content is not imported
A property whose value is an object, or an array containing objects or arrays, SHALL NOT become a field. The read statistics SHALL report each such property name once, with the number of records it occurred in.

#### Scenario: Nested owner object
- **WHEN** records contain `"owner":{"mail":"a@example.com"}`
- **THEN** no field `owner` is delivered and the read summary warns that `owner` was skipped as nested content

### Requirement: Field set across records
The fields of a JSON source SHALL be the union of the property names of all its records, in order of first occurrence. A record without a given property SHALL deliver null for it.

#### Scenario: Optional property
- **WHEN** only the second of two records has the property `due`
- **THEN** both records have the field `due`, and it is null in the first record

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
