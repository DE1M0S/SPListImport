# value-conversion Specification

## Purpose

Converts neutral source values into values SharePoint accepts, driven only by
the target field's schema and the import settings. This makes the same data
convert identically from every source format.

## Requirements

### Requirement: Converter selection by field type
The importer SHALL choose the converter for a mapped field from the field's SharePoint type (`TypeAsString`). Supporting a new field type SHALL require only a new converter and its registration, with no change to the import engine.

#### Scenario: Registered type
- **WHEN** a source column is mapped to a field of type `Currency`
- **THEN** its values are converted by the Currency converter

#### Scenario: New converter without engine change
- **WHEN** a converter for an additional field type is registered
- **THEN** fields of that type are converted by it without changes to the engine

### Requirement: Unsupported field types
A mapping to a field whose type has no registered converter or resolver SHALL stop the run before conversion, as the column-mapping capability defines. If the conversion stage nevertheless receives a non-null value for such a field, the record SHALL get the error `unsupported-field-type` and SHALL NOT be written.

#### Scenario: Manual mapping to a Geolocation field
- **WHEN** the profile maps a column to a field of type `Geolocation`
- **THEN** the run stops before conversion and names the field and its unsupported type

#### Scenario: Value reaches the conversion stage
- **WHEN** the conversion stage receives a non-null value for a field whose type has no converter
- **THEN** the record is invalid with `unsupported-field-type`

### Requirement: Null values are not written
A null value SHALL convert to "no value" for every field type, and the field SHALL be left out of the item that is written, so that SharePoint applies the field's default value.

#### Scenario: Empty cell
- **WHEN** a record has null for a Number field
- **THEN** no conversion issue is raised and the field is not part of the written item

### Requirement: Single-value fields reject several values
For a field that holds one value, a list with exactly one item SHALL be converted as that item. A list with more than one item SHALL cause the error `multiple-values-not-allowed`.

#### Scenario: List into a Text field
- **WHEN** a JSON list `["Red","Blue"]` is mapped to a Text field
- **THEN** the record gets the error `multiple-values-not-allowed` for that field

### Requirement: Conversion problems are issues
A value that cannot be converted SHALL NOT stop the import run. It SHALL produce an issue with severity, a stable code, the field name and a message, and the record SHALL be invalid if the severity is `Error`.

#### Scenario: One bad value among many
- **WHEN** record 3 of 100 has an invalid number
- **THEN** all 100 records are converted, and only record 3 has an error

### Requirement: Text and Note values
For Text and Note fields, strings SHALL be kept as they are. Decimals SHALL be written in invariant notation without grouping, booleans as `true` or `false`, and date-times in ISO 8601 (date only if the time is midnight). A line break in a value for a Text field SHALL cause the error `text-line-break`.

#### Scenario: Number into Text
- **WHEN** the decimal 1234.5 is mapped to a Text field
- **THEN** the written value is `1234.5`

#### Scenario: Line break in single-line text
- **WHEN** a value with a line break is mapped to a Text field
- **THEN** the record gets the error `text-line-break`

### Requirement: Rich text is encoded
For Note fields with rich text enabled, the converter SHALL HTML-encode the text and turn line breaks into HTML line breaks, so that the text appears literally and is never interpreted as markup.

#### Scenario: Markup characters
- **WHEN** the string `a < b` is mapped to a rich-text Note field
- **THEN** SharePoint displays `a < b` as text

### Requirement: Number parsing
Number, Integer and Currency fields SHALL accept decimals as they are. Strings SHALL be parsed with the decimal and group separators of the `culture` option. A group separator SHALL be accepted only between correct groups of three digits. Anything else SHALL cause the error `number-invalid`.

#### Scenario: German notation
- **WHEN** `culture` is `de-DE` and the value is `1.234,56`
- **THEN** the number 1234.56 is written

#### Scenario: Comma decimal under the invariant culture
- **WHEN** `culture` is `invariant` and the value is `1,5`
- **THEN** the record gets the error `number-invalid` and no value 15 is written

### Requirement: Currency symbols and percentages
Currency fields SHALL also accept the culture's currency symbol around the number. Number fields shown as percentage SHALL also accept a trailing percent sign, and divide that value by 100.

#### Scenario: Euro amount
- **WHEN** `culture` is `de-DE` and the value `12,50 €` is mapped to a Currency field
- **THEN** 12.50 is written

#### Scenario: Percentage
- **WHEN** the value `45%` is mapped to a Number field shown as percentage
- **THEN** 0.45 is written

### Requirement: Integer values
Integer fields SHALL accept only whole numbers. A value with a fractional part SHALL cause the error `number-not-integer`.

#### Scenario: Fraction into Integer
- **WHEN** the value 2.5 is mapped to an Integer field
- **THEN** the record gets the error `number-not-integer`

### Requirement: Number precision
A number with more than 15 significant digits SHALL be written rounded to 15 significant digits, with the warning `number-precision-lost`.

#### Scenario: Long number
- **WHEN** the value 1234567890.1234567 is mapped to a Number field
- **THEN** the written value has 15 significant digits and the record has the warning `number-precision-lost`

### Requirement: Boolean values
Boolean fields SHALL accept booleans, the numbers 1 and 0, and, case-insensitively and regardless of culture, the strings `true`, `false`, `yes`, `no`, `1`, `0`, `ja`, `nein`. Any other value SHALL cause the error `boolean-invalid`.

#### Scenario: German word
- **WHEN** the value `Ja` is mapped to a Boolean field
- **THEN** true is written

#### Scenario: Unknown word
- **WHEN** the value `maybe` is mapped to a Boolean field
- **THEN** the record gets the error `boolean-invalid`

### Requirement: Date parsing
DateTime fields SHALL accept date-times as they are. Strings SHALL be parsed first with the `dateFormats` patterns in order, then as ISO 8601. If no `dateFormats` are set, the culture's short date and short date-time patterns are tried as well. Numbers SHALL cause the error `date-invalid` and SHALL NOT be read as Excel serial dates.

#### Scenario: Configured pattern
- **WHEN** `dateFormats` is `["dd.MM.yyyy"]` and the value is `01.03.2024`
- **THEN** the date 2024-03-01 is written

#### Scenario: Serial number in a text source
- **WHEN** the CSV value `45352` is mapped to a DateTime field
- **THEN** the record gets the error `date-invalid`

### Requirement: Date-time time zone
A date-time without an offset SHALL be interpreted as wall-clock time in the site's regional time zone. A value with an offset SHALL denote that exact instant. A local time that does not exist on that day SHALL cause the error `date-invalid-local-time`. An ambiguous local time SHALL use the earlier instant and add the warning `date-ambiguous-local-time`.

#### Scenario: Wall-clock time preserved
- **WHEN** the site time zone is Berlin and the value is 2024-03-01 09:00 without offset
- **THEN** the item shows 09:00 on 2024-03-01 in SharePoint

#### Scenario: Skipped hour
- **WHEN** the site time zone is Berlin and the value is 2024-03-31 02:30 without offset
- **THEN** the record gets the error `date-invalid-local-time`

### Requirement: Date-only fields
For date-only DateTime fields, the calendar date as written in the source SHALL be used. A time other than midnight SHALL cause the error `date-has-time`.

#### Scenario: Midnight UTC string
- **WHEN** the value `2024-03-01T00:00:00Z` is mapped to a date-only field on a site in New York
- **THEN** the item shows 2024-03-01

#### Scenario: Time on a date-only field
- **WHEN** the value 2024-03-01 14:30 is mapped to a date-only field
- **THEN** the record gets the error `date-has-time`

### Requirement: Date range
Dates before 1900-01-01 or after 8900-12-31 SHALL cause the error `date-out-of-range`.

#### Scenario: Year 1899
- **WHEN** the value 1899-12-31 is mapped to a DateTime field
- **THEN** the record gets the error `date-out-of-range`

### Requirement: Choice values
A Choice value SHALL match one of the field's choices, trimmed and case-insensitively, and the field's own spelling of that choice SHALL be written. Without a match, a field that allows fill-in values SHALL get the value as given with the warning `choice-fill-in`. Otherwise the record SHALL get the error `choice-invalid`.

#### Scenario: Different case
- **WHEN** the field has the choice `In Progress` and the value is `in progress`
- **THEN** `In Progress` is written

#### Scenario: Unknown choice
- **WHEN** the value `Paused` matches no choice and fill-in is not allowed
- **THEN** the record gets the error `choice-invalid`

### Requirement: Multi-value input
Multi-value fields SHALL accept a list, or a string split at the `multiValueDelimiter`. Items SHALL be trimmed and empty items dropped. A repeated item SHALL be kept once, with the warning `duplicate-value-removed`. A single non-list value SHALL be treated as a one-item list.

#### Scenario: Delimited string
- **WHEN** `multiValueDelimiter` is `;` and the value is `Red; Blue;`
- **THEN** the items `Red` and `Blue` are converted

#### Scenario: List and string convert alike
- **WHEN** one source delivers the list `Red`, `Blue` and another the string `Red;Blue`
- **THEN** both convert to the same MultiChoice value

### Requirement: MultiChoice values
Each item of a MultiChoice value SHALL be matched like a Choice value. Any unmatched item SHALL make the record invalid with `choice-invalid`, unless the field allows fill-in values.

#### Scenario: One unknown item
- **WHEN** the field has the choices `Red` and `Blue` and the value is `Red;Green`
- **THEN** the record gets the error `choice-invalid` naming `Green`

### Requirement: URL values
URL fields SHALL accept `address` or `address, description`, split at the first comma followed by a space. The address SHALL be an absolute `http`, `https` or `mailto` URI of at most 255 characters. Otherwise the record SHALL get the error `url-invalid`. Without a description, the address SHALL be used as the description.

#### Scenario: With description
- **WHEN** the value is `https://contoso.sharepoint.com/sites/projects, Project site`
- **THEN** the link points to that address and shows `Project site`

#### Scenario: Relative address
- **WHEN** the value is `/sites/projects`
- **THEN** the record gets the error `url-invalid`
