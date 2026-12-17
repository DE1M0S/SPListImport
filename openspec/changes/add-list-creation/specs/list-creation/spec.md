# Spec Delta

## Purpose

Creates a SharePoint Online list that does not exist yet, from a reviewable
list definition that is inferred from the source or written by the user,
as an explicit and confirmed step of an import.

## ADDED Requirements

### Requirement: List definition document
A list definition SHALL be a JSON document with a version, an optional list title, URL segment and description, an optional source field for `Title`, and an ordered list of fields. Each field SHALL have a source field name, display name, internal name and type, plus the settings of its type. A JSON Schema for it SHALL ship with the module.

#### Scenario: Shipped schema
- **WHEN** a user opens `schemas/list-definition.schema.json` in an editor with JSON Schema support
- **THEN** the editor validates and completes a list definition file

### Requirement: Declarable field types
A list definition SHALL accept the field types `Text`, `Note`, `Number`, `Currency`, `Boolean`, `DateTime`, `Choice`, `MultiChoice`, `URL`, `User` and `UserMulti`. `Choice` and `MultiChoice` SHALL list their choices and MAY set `fillIn`, which defaults to `true`. Other types, among them `Lookup` and managed metadata, SHALL be rejected.

#### Scenario: Choice declared by hand
- **WHEN** a definition declares the field `Status` as `Choice` with the choices `Open` and `Closed`
- **THEN** the definition is valid

#### Scenario: Lookup declared
- **WHEN** a definition declares a field of type `Lookup`
- **THEN** the definition is rejected, naming the field and the supported types

### Requirement: Fill-in choices
A created `Choice` or `MultiChoice` field SHALL allow fill-in values unless its definition sets `fillIn` to `false`, so that later imports with new values succeed with the warning `choice-fill-in`.

#### Scenario: New value in a later import
- **WHEN** the list was created with the choice field `Status` (`Open`, `Closed`) and a later import brings the value `Paused`
- **THEN** `Paused` is written with the warning `choice-fill-in` and the record is valid

#### Scenario: Fill-in switched off
- **WHEN** the definition sets `fillIn` to `false` for `Status` and a record has the value `Paused`
- **THEN** the record gets the error `choice-invalid`

### Requirement: Invalid definitions stop the run
A list definition that is not valid JSON, does not match the schema, has unknown keys, or repeats a display name or internal name SHALL stop the run before connecting, with all errors reported together and each located by a JSON pointer.

#### Scenario: Duplicate internal name
- **WHEN** two fields of a definition have the internal name `ProjectCode`
- **THEN** the run stops before connecting and names both JSON pointers

### Requirement: Internal names
For an inferred field, the internal name SHALL be derived from the source field name: transliterated to ASCII letters and digits, starting with a letter, at most 32 characters, and unique within the definition. A name that equals a SharePoint built-in field name SHALL get a numeric suffix.

#### Scenario: Umlauts and spaces
- **WHEN** the source column is `Größe (cm)`
- **THEN** the internal name is `GroesseCm` and the display name is `Größe (cm)`

#### Scenario: Built-in name
- **WHEN** a source column is named `Modified` and is not used as `Title`
- **THEN** the field's display name is `Modified`, its internal name is `Modified1`, and a note says that it does not replace the built-in field

### Requirement: Title field
The source field used for the built-in `Title` SHALL be the one the definition names, otherwise a source field that matches `Title` by the mapping rules. That field SHALL not be created; `Title` takes its display name. Without such a field, `Title` SHALL be made optional.

#### Scenario: Column named Title
- **WHEN** a CSV has a column `Title`
- **THEN** no extra field is created and the column is imported into the built-in `Title`

#### Scenario: Title from another column
- **WHEN** the definition names `Project name` as the title field
- **THEN** the built-in `Title` is shown as `Project name` and receives that column

#### Scenario: No title column
- **WHEN** no source field is used for `Title`
- **THEN** the created list's `Title` is optional and the records are valid without it

### Requirement: Definition command
The command `New-SPListDefinition` SHALL read a source with the source parameters of `Import-SPListData` and return the inferred definition with each field's notes. With `-OutFile` it SHALL write the definition as JSON, and SHALL refuse an existing file unless `-Force` is given. It SHALL NOT connect to SharePoint.

#### Scenario: Offline proposal
- **WHEN** `New-SPListDefinition -Path projects.xlsx -OutFile projects.list.json` runs without a connection
- **THEN** the file holds one field per column with its inferred type, and the list title `projects`

#### Scenario: Existing output file
- **WHEN** `-OutFile` names an existing file and `-Force` is not given
- **THEN** the command stops and the file is unchanged

### Requirement: List creation is opt-in
`Import-SPListData` SHALL create a missing list only with `-CreateList`. Without it, a missing list SHALL stop the run as before, and the message SHALL mention `-CreateList`. `-ListDefinition` without `-CreateList` SHALL stop the run before connecting.

#### Scenario: Missing list without opt-in
- **WHEN** the target list `Projects 2027` does not exist and `-CreateList` is not given
- **THEN** the run stops with `ListNotFound`, mentions `-CreateList`, and creates nothing

#### Scenario: Definition without opt-in
- **WHEN** `-ListDefinition projects.list.json` is given without `-CreateList`
- **THEN** the run stops before connecting

### Requirement: Definition source for a new list
With `-CreateList` and a missing list, the run SHALL use the definition from `-ListDefinition` when given, and infer one from the source otherwise. A definition title that differs from the `-List` value SHALL stop the run before connecting. The new list's title SHALL be the `-List` value.

#### Scenario: Reviewed definition
- **WHEN** the run gets `-CreateList -ListDefinition projects.list.json` where the user changed a field from `Text` to `Choice`
- **THEN** the planned list has that field as `Choice`

#### Scenario: Title mismatch
- **WHEN** `-List` is `Projects` and the definition's title is `Contracts`
- **THEN** the run stops before connecting and names both titles

### Requirement: Existing list is never changed
When the target list exists, `-CreateList` and `-ListDefinition` SHALL have no effect on SharePoint: the run SHALL import into the existing list, SHALL NOT create, change or remove any field, and SHALL state that the list exists.

#### Scenario: Re-run after creation
- **WHEN** a run with `-CreateList` targets a list that an earlier run created
- **THEN** the run imports into it like any existing list and creates no field

#### Scenario: Field missing in the existing list
- **WHEN** the definition has a field `Budget` that the existing list lacks
- **THEN** the field is not created and the column is reported as unmapped

### Requirement: Planned schema in the dry run
With `-CreateList` and a missing list, mapping, conversion and validation SHALL run against the planned fields as if the list existed, with the site's time zone. The dry run output SHALL state that the list will be created and show each planned field with type, settings and notes. A dry run SHALL create nothing.

#### Scenario: Dry run of a new list
- **WHEN** a dry run with `-CreateList` reads 300 records for a missing list
- **THEN** the output lists the planned fields and the records' statuses against them, and the site has no new list

### Requirement: Permission to create lists
Creating a list SHALL require the `ManageLists` permission on the site. Without it, a dry run SHALL warn that a real import would stop, and an executing run SHALL stop before creating anything.

#### Scenario: Missing permission
- **WHEN** an executing run with `-CreateList` has no `ManageLists` permission
- **THEN** the run stops with a permission error and creates no list and no item

### Requirement: List URL
The new list's URL segment SHALL be the definition's URL segment, or else derived from the title like an internal name. If a list or library already uses that URL on the site, the run SHALL stop before creating anything.

#### Scenario: URL taken
- **WHEN** the title `Projects 2027` derives the URL `Lists/Projects2027` and a list already has that URL
- **THEN** the run stops before creating anything and names the URL

### Requirement: Creation before the first item
An executing run SHALL create the list only after confirmation and only if at least one record is valid. It SHALL create the list, then every planned field, add the fields to the default view, and read the list's schema back before it writes the first item.

#### Scenario: No valid record
- **WHEN** an executing run with `-CreateList` has no valid record
- **THEN** no list is created

#### Scenario: Normal creation
- **WHEN** an executing run with `-CreateList` creates a list with 8 planned fields and has 300 valid records
- **THEN** the list exists with the 8 fields in its default view before the first item is written

### Requirement: Read-back must match the plan
After creation, the run SHALL compare the read-back fields with the planned fields by internal name and type. On any difference it SHALL write no item and report the difference.

#### Scenario: Renamed internal name
- **WHEN** SharePoint stores a planned field under another internal name
- **THEN** no item is written, and the report names the planned and the actual internal name

### Requirement: Partial creation failure
If creating the list or a field fails, the run SHALL write no item, SHALL NOT delete what it created, and SHALL report the list and each field as created or failed, with the reason. The message SHALL say that the list remains and how to continue.

#### Scenario: Field fails
- **WHEN** the list is created and the fourth of 8 fields fails
- **THEN** no item is written, the report shows the list and 3 fields as created and 1 as failed, and the list remains on the site

### Requirement: Creation in report and result
The report and the result object SHALL record whether a list was planned or created, its title, URL and ID, and each field with internal name, type and outcome, without source values except choices.

#### Scenario: Report of a created list
- **WHEN** an executing run created the list `Projects 2027` with 8 fields
- **THEN** the report's list creation section names the list, its ID and the 8 fields as created
