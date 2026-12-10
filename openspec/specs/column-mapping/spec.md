# column-mapping Specification

## Purpose

Decides which source field is written to which SharePoint target field. It
maps automatically where the match is unambiguous, applies manual overrides,
and reports every gap before any record is converted.

## Requirements

### Requirement: Automatic matching stages
For each source field without a manual mapping, the importer SHALL try, in order: (1) equality with a target internal name, (2) equality with a target display name, (3) equality of normalized names. Equality in stages 1 and 2 SHALL ignore case. Only writable, supported target fields SHALL be candidates. The first stage that yields any candidate decides.

#### Scenario: Internal name wins over display name
- **WHEN** the source field is `DueDate`, the field with internal name `DueDate` has display name `Deadline`, and another field has display name `DueDate`
- **THEN** the source field is mapped to the field with internal name `DueDate`

#### Scenario: Display name match
- **WHEN** the source field is `Due Date` and a target field has display name `Due Date` and internal name `DueDate`
- **THEN** the source field is mapped to `DueDate` by display name

#### Scenario: Normalized match
- **WHEN** the source field is `due_date` and a target field has display name `Due Date`
- **THEN** the source field is mapped to that field by normalized name

### Requirement: Name normalization
The normalized form of a name SHALL be computed by decoding SharePoint `_xHHHH_` escapes, removing diacritics (so `ü` becomes `u`), replacing `ß` with `ss`, lower-casing with invariant culture, and removing every character that is not a letter or digit.

#### Scenario: Escaped internal name
- **WHEN** a target field has internal name `Project_x0020_Lead` and the source field is `project lead`
- **THEN** both normalize to `projectlead` and match

#### Scenario: Diacritics
- **WHEN** the source field is `Fällig am` and a target display name is `Faellig am`
- **THEN** they do not match automatically, because they normalize to `falligam` and `faelligam`

### Requirement: Ambiguous matches are not applied
If the deciding stage yields more than one target field for a source field, the source field SHALL remain unmapped and be reported as ambiguous with all candidate fields. If several source fields are automatically matched to the same target field, none of them SHALL be mapped to it, and the conflict SHALL be reported.

#### Scenario: Two candidates
- **WHEN** the source field is `Owner`, no internal name is `Owner`, and two target fields both have the display name `Owner`
- **THEN** `Owner` is not mapped and the report lists both target fields as candidates

#### Scenario: Two sources, one target
- **WHEN** the source fields `Due Date` and `due-date` both match the target field `DueDate`
- **THEN** neither is mapped and the report names both source fields and the target

### Requirement: Manual mapping overrides
A manual mapping SHALL map a source field to a target internal name, or to null to ignore the source field. Mappings given as a command parameter SHALL override profile mappings for the same source field, and manual mappings SHALL override automatic matching. A manual target SHALL be matched against internal names only, ignoring case.

#### Scenario: Override an automatic match
- **WHEN** the source field `Status` would match the target `Status` automatically, but the profile maps `Status` to `ProjectStatus`
- **THEN** `Status` is mapped to `ProjectStatus`

#### Scenario: Ignore a source field
- **WHEN** the profile maps the source field `Internal Notes` to null
- **THEN** `Internal Notes` is not imported, and the mapping table shows it as ignored by the user

#### Scenario: Parameter over profile
- **WHEN** the profile maps `Lead` to `Owner` and the command's mapping parameter maps `Lead` to `ProjectLead`
- **THEN** `Lead` is mapped to `ProjectLead`

### Requirement: Invalid manual mappings stop the run
The run SHALL stop before any record is converted if a manual mapping targets a field that does not exist, is not writable, or has an unsupported type. The error SHALL name the source field, the target and the reason. A target given as a display name SHALL be named as such, with its internal name suggested.

#### Scenario: Display name used as target
- **WHEN** the profile maps `Lead` to `Project Lead`, and `Project Lead` is the display name of the field `ProjectLead`
- **THEN** the run stops and the error suggests the internal name `ProjectLead`

#### Scenario: Non-writable target
- **WHEN** the profile maps `Created On` to `Created`
- **THEN** the run stops and the error states that `Created` is not writable

### Requirement: One source per target
The final mapping SHALL map at most one source field to each target field. If manual mappings, or a manual mapping together with an automatic match, map two source fields to the same target, the run SHALL stop before any record is converted, naming both source fields.

#### Scenario: Manual conflicts with automatic
- **WHEN** the source field `Title` matches the target `Title` automatically and the profile also maps `Name` to `Title`
- **THEN** the run stops and names `Title` and `Name` as both mapped to `Title`

### Requirement: Mapped source field missing
If a manual mapping names a source field that the source does not contain, the importer SHALL report a warning and continue without it.

#### Scenario: Profile reused for an older file
- **WHEN** the profile maps `Budget` to `Budget` and the source has no field `Budget`
- **THEN** the run continues and warns that the mapped source field `Budget` is missing

### Requirement: Mapping coverage report
The importer SHALL report source fields that remain unmapped as warnings. It SHALL report a required target field without a mapping as an error if the field has no default value, and as a warning if it has one. Every run with an error of this kind SHALL stop before writing.

#### Scenario: Required field without default
- **WHEN** the required field `Title` has no default value and no source field is mapped to it
- **THEN** the dry run reports an error for `Title`, and a real import stops before writing

#### Scenario: Unmapped extra column
- **WHEN** the source has a field `Comment` that matches no target
- **THEN** the dry run reports `Comment` as unmapped and the import of the other fields proceeds

### Requirement: Mapping table in the dry run
The dry run SHALL show the final mapping as a table of source field, target display name, target internal name, target type, and how the row was decided: internal name, display name, normalized name, profile, parameter, or ignored.

#### Scenario: Mixed origins
- **WHEN** one field is matched by display name and another is mapped by the profile
- **THEN** the table shows `display name` and `profile` as the respective origins
