# Spec Delta

## MODIFIED Requirements

### Requirement: Text and Note values
For Text and Note fields, strings SHALL be kept as they are. Decimals SHALL be written in invariant notation without grouping, booleans as `true` or `false`, and date-times in ISO 8601 (date only if the time is midnight). A line break in a value for a Text field SHALL cause the error `text-line-break`. When `sharePointExportValues` is on, this SHALL apply to a line break that remains after the edges of the value were trimmed (see "Edge whitespace in single-line text").

#### Scenario: Number into Text
- **WHEN** the decimal 1234.5 is mapped to a Text field
- **THEN** the written value is `1234.5`

#### Scenario: Line break in single-line text
- **WHEN** a value with a line break is mapped to a Text field
- **THEN** the record gets the error `text-line-break`

#### Scenario: Line break inside the text with the option
- **WHEN** `sharePointExportValues` is on and the value `LIMS 1` + line break + `LIMS 2` is mapped to a Text field
- **THEN** the record gets the error `text-line-break`

### Requirement: Multi-value input
Multi-value fields SHALL accept a list, or a string split at the `multiValueDelimiter`. When `sharePointExportValues` is on and the string contains `;#`, it SHALL be split at `;#` instead. Items SHALL be trimmed and empty items dropped. A repeated item SHALL be kept once, with the warning `duplicate-value-removed`. A single non-list value SHALL be treated as a one-item list.

#### Scenario: Delimited string
- **WHEN** `multiValueDelimiter` is `;` and the value is `Red; Blue;`
- **THEN** the items `Red` and `Blue` are converted

#### Scenario: List and string convert alike
- **WHEN** one source delivers the list `Red`, `Blue` and another the string `Red;Blue`
- **THEN** both convert to the same MultiChoice value

#### Scenario: SharePoint export delimiter
- **WHEN** `sharePointExportValues` is on and the value `Berlin;#Hamburg` is mapped to a managed metadata field that allows several values
- **THEN** the items `Berlin` and `Hamburg` are converted

#### Scenario: Export delimiter without the option
- **WHEN** `sharePointExportValues` is off and the value `Red;#Blue` is mapped to a MultiChoice field
- **THEN** the value is split at `;`, and the item `#Blue` gets the error `choice-invalid`

## ADDED Requirements

### Requirement: SharePoint export lookup notation
When `sharePointExportValues` is on, a string value for a Lookup or LookupMulti field that has the form `Label;#ID`, or several such pairs joined by `;#`, SHALL be read as its labels in order. Each ID SHALL be a whole number and SHALL be ignored, because it identifies an item of the source list. The labels SHALL then be resolved like any other lookup value. A value that is not in this form SHALL be handled as without the option.

#### Scenario: One lookup pair
- **WHEN** `sharePointExportValues` is on and the value `Alpha;#17` is mapped to a Lookup field whose lookup list has one item titled `Alpha`
- **THEN** the field is written with the ID of that item in the target's lookup list, not 17

#### Scenario: Several lookup pairs
- **WHEN** `sharePointExportValues` is on and the value `Alpha;#17;#Beta;#23` is mapped to a LookupMulti field
- **THEN** the labels `Alpha` and `Beta` are resolved

#### Scenario: Several pairs for a single-value lookup
- **WHEN** `sharePointExportValues` is on and the value `Alpha;#17;#Beta;#23` is mapped to a Lookup field
- **THEN** the record gets the error `multiple-values-not-allowed`

#### Scenario: Label not in the target
- **WHEN** `sharePointExportValues` is on and the value `Delta;#40` is mapped to a Lookup field and no item of the lookup list is titled `Delta`
- **THEN** the record gets the error `lookup-not-found`

#### Scenario: No pair notation
- **WHEN** `sharePointExportValues` is on and the value `Alpha` is mapped to a Lookup field
- **THEN** `Alpha` is resolved as without the option

### Requirement: Edge whitespace in single-line text
When `sharePointExportValues` is on, a string value for a Text field SHALL have line breaks, tabs and spaces removed from its start and end. If anything was removed, the record SHALL get the warning `text-trimmed`, and the trimmed text SHALL be written. Without the option, values SHALL be kept as they are.

#### Scenario: Line break at the end
- **WHEN** `sharePointExportValues` is on and the value `LIMS-0042` followed by a line break is mapped to a Text field
- **THEN** `LIMS-0042` is written and the record gets the warning `text-trimmed`

#### Scenario: Nothing to trim
- **WHEN** `sharePointExportValues` is on and the value `LIMS-0042` is mapped to a Text field
- **THEN** `LIMS-0042` is written without an issue
