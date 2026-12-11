# xml-source Specification

## Purpose

Reads XML files into records of the neutral source model. It covers which
elements are records, how their content becomes flat fields, and safe
parsing of untrusted files.

## Requirements

### Requirement: XML format
The importer SHALL read `.xml` files with the XML source adapter. A file that is not well-formed XML SHALL fail the read and report the line and position of the first error.

#### Scenario: Malformed file
- **WHEN** an `.xml` file has an unclosed element on line 40
- **THEN** reading fails and the error names line 40

### Requirement: Default record selection
Without a record-path option, each child element of the document's root element SHALL be one record.

#### Scenario: Flat export
- **WHEN** the root element `<projects>` contains three `<project>` elements
- **THEN** three records are delivered

### Requirement: Record path option
A record-path option SHALL select the record elements by a slash-separated sequence of element names from the root element, for example `export/projects/project`. If no element matches, reading SHALL fail with a message naming the path.

#### Scenario: Records below a wrapper
- **WHEN** the record path is `export/projects/project` and the document has `<export><meta/><projects>` with two `<project>` elements
- **THEN** two records are delivered and `<meta>` is ignored

#### Scenario: Path matches nothing
- **WHEN** the record path is `export/items/item` and no such element exists
- **THEN** reading fails and the error names `export/items/item`

### Requirement: Fields from child elements
Each child element of a record that contains only text SHALL become a field named by the element's local name, with its text content as a string value. An empty element, or one marked `xsi:nil="true"`, SHALL deliver null.

#### Scenario: Simple child elements
- **WHEN** a record is `<project><title>Alpha</title><budget>12.50</budget></project>`
- **THEN** the record has `title` = `Alpha` and `budget` = the string `12.50`

### Requirement: Fields from attributes
Each attribute of a record element SHALL become a field named `@` followed by the attribute's local name, with the attribute value as a string. Namespace declarations SHALL NOT become fields.

#### Scenario: Attribute field
- **WHEN** a record is `<project id="P-7"><title>Alpha</title></project>`
- **THEN** the record has `@id` = `P-7` and `title` = `Alpha`

### Requirement: Repeated elements become lists
If a record contains several text-only child elements with the same local name, their values SHALL form one list field in document order, with empty elements omitted.

#### Scenario: Multiple tags
- **WHEN** a record contains `<tag>Red</tag><tag>Blue</tag>`
- **THEN** the field `tag` is the list `Red`, `Blue`

### Requirement: Nested content is not imported
A child element of a record that itself contains child elements SHALL NOT become a field. The read statistics SHALL report each such element name once, with the number of records it occurred in.

#### Scenario: Nested owner element
- **WHEN** records contain `<owner><mail>a@example.com</mail></owner>`
- **THEN** no field `owner` or `mail` is delivered and the read summary warns that `owner` was skipped as nested content

### Requirement: Field set across records
The fields of an XML source SHALL be the union of the field names of all its records, in order of first occurrence. A record without a given field SHALL deliver null for it.

#### Scenario: Optional element
- **WHEN** only the second of two records contains `<due>`
- **THEN** both records have the field `due`, and it is null in the first record

### Requirement: Secure XML parsing
The XML adapter SHALL NOT process document type definitions and SHALL NOT resolve external entities or fetch external resources. A file containing a DTD SHALL fail the read with a message that DTDs are not supported.

#### Scenario: External entity
- **WHEN** a file declares `<!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]>`
- **THEN** reading fails, no file outside the source is opened, and no entity content appears in any record

### Requirement: XML locators
XML record locators SHALL name the file, the record's 1-based index among the selected records, and the line number of the record's start tag.

#### Scenario: Locator in a report
- **WHEN** the fifth selected record starts on line 88 of `projects.xml`
- **THEN** its locator shows `projects.xml`, record 5, line 88
