# Spec Delta

## Purpose

Reads the target SharePoint list's field schema into field descriptors and
decides which fields can be written, so that mapping, conversion and
validation are driven by the list rather than by hard-coded assumptions.

## ADDED Requirements

### Requirement: Field descriptors
For every field of the target list, the importer SHALL build a descriptor with: display name, internal name, type (`TypeAsString`), required, read-only, hidden, default value, and, where the type has them, choices and fill-in allowed, maximum length, minimum and maximum value, date-only flag, multiple values allowed, unique values enforced, lookup list and lookup field, user selection mode, and term set ID.

#### Scenario: Choice field
- **WHEN** the list has a required Choice field `Status` with choices `Open` and `Closed` and no fill-in
- **THEN** its descriptor has internal name `Status`, type `Choice`, required true, choices `Open`, `Closed` and fill-in allowed false

#### Scenario: Lookup field
- **WHEN** the list has a multi-value Lookup field `Projects` pointing to the `Title` field of the list `Project Register`
- **THEN** its descriptor has type `LookupMulti`, multiple values allowed true, the ID of `Project Register` as lookup list, and `Title` as lookup field

### Requirement: Site regional time zone
Together with the field descriptors, the importer SHALL read the target site's regional time zone and provide it to value conversion, so that date-time values without an offset can be interpreted as the site's local time.

#### Scenario: Site in Central Europe
- **WHEN** the target site's regional settings use the time zone `W. Europe Standard Time`
- **THEN** the schema information for the run includes that time zone

### Requirement: Schema read once per run
The importer SHALL read the target list's schema once per import run, before any record is converted, and use that schema for the whole run. It SHALL NOT keep a schema between runs.

#### Scenario: Schema changed between runs
- **WHEN** a field is added to the list after a first import run and a second run starts
- **THEN** the second run sees the new field

### Requirement: Writable target fields
A field SHALL be a writable target only if it is not read-only, not hidden, not of type Computed, Calculated, Counter, File, Attachments, ContentTypeId or Guid, and not one of the system fields `ID`, `Created`, `Modified`, `Author`, `Editor` and `ContentType`. Every excluded field SHALL carry the reason for its exclusion.

#### Scenario: Calculated field
- **WHEN** the list has a Calculated field `DaysOpen`
- **THEN** `DaysOpen` is not a writable target, and its exclusion reason says it is calculated

#### Scenario: Created field
- **WHEN** the source has a column `Created`
- **THEN** the system field `Created` is not offered as a writable target

### Requirement: Unsupported field types are reported
A writable target field whose type has no registered converter SHALL be classified as unsupported. The dry run SHALL list every unsupported writable field with its display name, internal name and type.

#### Scenario: Location field
- **WHEN** the list has a writable field of type `Location` and no converter supports `Location`
- **THEN** the dry run lists that field as unsupported with its type

### Requirement: No schema changes
The importer SHALL NOT create, change or delete fields, content types, views or list settings of the target list or site.

#### Scenario: Source column without a target field
- **WHEN** the source has a column that matches no field of the list
- **THEN** no field is created, and the column is reported as unmapped

### Requirement: Field overview in the dry run
The dry run SHALL show all fields of the target list with their display name, internal name, type, required flag, and whether each is writable and supported or the reason it is excluded.

#### Scenario: Overview
- **WHEN** a dry run runs against a list with 12 fields, 7 of them writable
- **THEN** the output shows 12 fields, with 7 marked writable and an exclusion reason for each of the other 5
