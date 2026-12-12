# source-adapters Specification

## Purpose

Defines the contract every data source of SPListImport fulfils. Each source
delivers a neutral, format-independent record model, so mapping, conversion,
validation and writing never depend on the source format.

## Requirements

### Requirement: Neutral record model
Every source adapter SHALL deliver its data as a sequence of records. Each record SHALL have a source locator and an ordered set of fields, each with a unique name and one value. A value SHALL be exactly one of: null, string, decimal number, boolean, date-time, or a list whose items are each a non-null string, decimal number, boolean or date-time.

#### Scenario: Tabular row becomes a record
- **WHEN** a source contains a header `Title, Amount` and a data row `Alpha, 12.5`
- **THEN** the adapter delivers one record with the fields `Title` and `Amount`, in that order

#### Scenario: Unsupported value kind is never delivered
- **WHEN** a source contains a value that cannot be represented by one of the neutral value kinds
- **THEN** the adapter does not deliver that value as a field value and records a read issue for that record instead

### Requirement: Field names are unique per source
An adapter SHALL deliver field names exactly as the source defines them, with leading and trailing whitespace removed. If two fields of a source have the same name after trimming, compared case-insensitively, the adapter SHALL stop before delivering any record and name the duplicate fields.

#### Scenario: Duplicate field names
- **WHEN** a source defines the fields `Title`, `Owner` and `title `
- **THEN** reading fails before any record is delivered, and the error names `Title` and `title` with their positions

### Requirement: Empty values are null
An adapter SHALL deliver an empty value, or a string that is empty or whitespace-only, as null.

#### Scenario: Whitespace-only cell
- **WHEN** a field value in the source consists only of spaces
- **THEN** the field value in the record is null

### Requirement: Source locator
Every record SHALL carry a source locator that identifies the source file and the record's position in a form a user can find in the original file (for example worksheet and row, or line number). Every report entry about a record SHALL show its locator.

#### Scenario: Locator in a validation error
- **WHEN** the record from worksheet `Import`, row 17 of `projects.xlsx` fails validation
- **THEN** the error report identifies it as `projects.xlsx`, worksheet `Import`, row 17

### Requirement: Read issues invalidate a record
When an adapter cannot read part of a record, it SHALL still deliver the record, attach a read issue that describes the problem and its location, and continue with the next record. A record with at least one read issue SHALL be reported as invalid and SHALL NOT be written to SharePoint.

#### Scenario: Unreadable value
- **WHEN** one field of a record cannot be decoded
- **THEN** the record is delivered with a read issue, reported as invalid in the dry run and the import report, and not written

### Requirement: Empty records are skipped and counted
A record whose fields are all null SHALL be skipped. It SHALL NOT be validated or written, and SHALL be counted as an empty record.

#### Scenario: Blank row between data rows
- **WHEN** a source contains a completely empty row between two data rows
- **THEN** two records are processed and the read statistics show one skipped empty record

### Requirement: Read statistics
After reading, the importer SHALL report for each source the number of records read, the number of empty records skipped, the number of records with read issues, and the resulting number of candidate records for import.

#### Scenario: Statistics in the dry run
- **WHEN** a dry run reads a source with 10 data rows, of which 1 is empty and 1 has a read issue
- **THEN** the dry run output shows 10 read, 1 empty, 1 with read issues and 8 candidates

### Requirement: No type inference from text
An adapter SHALL deliver values from text-based formats as strings, without guessing numbers, dates or booleans from their content. Typed values SHALL be delivered only where the source format itself types them natively.

#### Scenario: Leading zeros preserved
- **WHEN** a text-based source contains the value `0042`
- **THEN** the record holds the string `0042`, not the number 42

### Requirement: Adapters have no knowledge of the target
An adapter SHALL produce the same records for a given source and given source options, regardless of the target list. It SHALL NOT access SharePoint.

#### Scenario: Same file, different target lists
- **WHEN** the same source file is read for two imports into lists with different schemas
- **THEN** both reads deliver identical records

### Requirement: Source-independent conversion
The value written to a SharePoint field SHALL depend only on the neutral value, the target field's schema and the import settings, never on which source format produced the value.

#### Scenario: Same date from different formats
- **WHEN** an XLSX cell holds the date 2024-03-01 and a CSV field holds the string `2024-03-01`, and both are mapped to the same DateTime field with the same settings
- **THEN** both are written as the same date

### Requirement: Source format selection
The importer SHALL choose the adapter from the source file extension, compared case-insensitively. An explicit format option SHALL override the extension. An unsupported or unknown format SHALL fail before any connection to SharePoint is made, and the error SHALL list the supported formats.

#### Scenario: Unsupported extension
- **WHEN** the user starts an import from `data.xls`
- **THEN** the import stops before connecting to SharePoint and lists the supported formats

#### Scenario: Explicit format override
- **WHEN** the user imports `export.txt` with the format option set to CSV
- **THEN** the CSV adapter reads the file

### Requirement: Source files are never modified
An adapter SHALL open source files read-only and SHALL NOT change, lock against other readers, or re-save them.

#### Scenario: File unchanged after import
- **WHEN** an import has read a source file
- **THEN** the file's content and last-modified time are unchanged

### Requirement: Field paths in hierarchical sources
A hierarchical source (JSON, XML) SHALL name a field that lies below the record by its path: the names from the record down to the value, joined by `.`. An attribute name keeps its `@` prefix at every level. The path SHALL be the field's name everywhere a source field name is used, including the mapping, import profiles and reports.

#### Scenario: JSON path
- **WHEN** a JSON record is `{"title":"Alpha","owner":{"mail":"adele@contoso.example.com"}}`
- **THEN** the record has the fields `title` and `owner.mail`, and `owner.mail` is `adele@contoso.example.com`

#### Scenario: XML path with an attribute
- **WHEN** an XML record is `<project><owner id="U-1"><mail>adele@contoso.example.com</mail></owner></project>`
- **THEN** the record has the fields `owner.@id` = `U-1` and `owner.mail` = `adele@contoso.example.com`

#### Scenario: Path used in a manual mapping
- **WHEN** the user maps `-Mapping @{ 'owner.mail' = 'OwnerMail' }` for a JSON source with that nested value
- **THEN** the value of `owner.mail` is converted for and written to the field `OwnerMail`

### Requirement: Field paths are unique like field names
Path names SHALL follow the rule "Field names are unique per source". A path that equals another field name, compared case-insensitively, SHALL stop the read before any record is delivered and name both, also when the other name is a literal name that contains a dot.

#### Scenario: Literal name collides with a path
- **WHEN** one JSON record has the property `"owner.mail"` and another has `"owner": {"mail": "..."}`
- **THEN** reading fails before any record is delivered, and the error names both `owner.mail` fields
