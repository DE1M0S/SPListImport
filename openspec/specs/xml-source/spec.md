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
Each attribute of a record element SHALL become a field named `@` followed by the attribute's local name, with the attribute value as a string. Namespace declarations and attributes in the XML Schema instance namespace (such as `xsi:nil` and `xsi:type`) SHALL NOT become fields, at any level.

#### Scenario: Attribute field
- **WHEN** a record is `<project id="P-7"><title>Alpha</title></project>`
- **THEN** the record has `@id` = `P-7` and `title` = `Alpha`

#### Scenario: Schema instance attributes
- **WHEN** a record contains `<budget xsi:nil="true"/>`
- **THEN** the field `budget` is null and no field `budget.@nil` is delivered

### Requirement: Repeated elements become lists
If a record contains several text-only child elements with the same local name, their values SHALL form one list field in document order, with empty elements omitted.

#### Scenario: Multiple tags
- **WHEN** a record contains `<tag>Red</tag><tag>Blue</tag>`
- **THEN** the field `tag` is the list `Red`, `Blue`

### Requirement: Field set across records
The fields of an XML source SHALL be the union of the field names of all its records, including path fields, in order of first occurrence. Within a record, fields SHALL be ordered as they occur in the document, the attributes of an element before its content. A record without a given field SHALL deliver null for it.

#### Scenario: Optional element
- **WHEN** only the second of two records contains `<due>`
- **THEN** both records have the field `due`, and it is null in the first record

#### Scenario: Text in one record, child elements in another
- **WHEN** the first record contains `<owner>unknown</owner>` and the second `<owner><mail>adele@contoso.example.com</mail></owner>`
- **THEN** both records have the fields `owner` and `owner.mail`; the first has `owner` = `unknown` and `owner.mail` null, the second has `owner` null and `owner.mail` set, and neither record has a read issue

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

### Requirement: Nested elements become path fields
A child element of a record that itself contains child elements SHALL NOT itself become a field. Instead, its content SHALL become fields named by their path from the record, at any depth: each text-only descendant element as a string, repeated text-only elements with the same local name as a list (empty ones omitted), and empty or `xsi:nil` elements as null. Names are local names.

#### Scenario: Nested owner element
- **WHEN** a record contains `<owner><mail>adele@contoso.example.com</mail></owner>`
- **THEN** the record has the field `owner.mail` = `adele@contoso.example.com`, no field `owner`, and no nested-content warning is shown for `owner`

#### Scenario: Deeper nesting
- **WHEN** a record contains `<owner><address><city>Seattle</city></address></owner>`
- **THEN** the record has the field `owner.address.city` = `Seattle`

#### Scenario: Repeated elements inside a nested element
- **WHEN** a record contains `<owner><tag>Red</tag><tag>Blue</tag></owner>`
- **THEN** the field `owner.tag` is the list `Red`, `Blue`

### Requirement: Repeated nested elements and mixed content are not imported
Several child elements with the same local name that contain child elements of their own SHALL NOT become fields, and neither SHALL anything inside them. An element that contains both non-whitespace text and child elements (mixed content) SHALL NOT become a field either. The read statistics SHALL report each such path once, with the number of records it occurred in.

#### Scenario: Repeated phases
- **WHEN** a record contains `<phase><name>Plan</name></phase><phase><name>Build</name></phase>`
- **THEN** no field `phase` or `phase.name` is delivered and the read summary warns that `phase` was skipped as nested content

#### Scenario: Mixed content
- **WHEN** a record contains `<note>Text <b>bold</b></note>`
- **THEN** no field `note` or `note.b` is delivered and the read summary warns that `note` was skipped

### Requirement: Skipped content where other records deliver a field
If a record skips content at a path where other records of the source deliver a field (the same path, or a path below it), that record SHALL get a read issue naming the path, so that no value is dropped silently.

#### Scenario: One phase in one record, two in another
- **WHEN** the first record contains one `<phase><name>Plan</name></phase>` and the second contains two `<phase>` elements with names
- **THEN** both records have the field `phase.name`, it is `Plan` in the first, and the second record has a read issue naming `phase`

### Requirement: Attributes below the record
Each attribute of an imported element below the record (a text-only element, or an element whose content becomes path fields) SHALL become a field named by the element's path, a `.`, `@` and the attribute's local name. For repeated text-only elements, an attribute SHALL form a list in document order, with missing and empty values omitted.

#### Scenario: Attribute of a child element
- **WHEN** a record contains `<amount currency="EUR">12.50</amount>`
- **THEN** the record has `amount` = `12.50` and `amount.@currency` = `EUR`

#### Scenario: Attributes of repeated elements
- **WHEN** a record contains `<tag id="1">Red</tag><tag id="2">Blue</tag>`
- **THEN** the field `tag` is the list `Red`, `Blue` and the field `tag.@id` is the list `1`, `2`
