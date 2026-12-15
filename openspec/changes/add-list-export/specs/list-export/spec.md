# Spec Delta

## Purpose

Export the items of an existing SharePoint Online list to a CSV, XLSX or JSON file, in value forms that the importer reads back to the same values.

## ADDED Requirements

### Requirement: Export command
The module SHALL provide `Export-SPListData`. It SHALL read the items of an existing SharePoint Online list, given by site URL and list title, URL or ID, and write them to the file given by `-Path`. The format SHALL follow the file extension (`.csv`, `.xlsx`, `.json`) or `-Format`. It SHALL accept the same connection parameters as `Import-SPListData`.

#### Scenario: Export to CSV
- **WHEN** the user runs `Export-SPListData -SiteUrl https://contoso.sharepoint.com/sites/pmo -List Projects -Path ./projects.csv` and the list has 3 items
- **THEN** `projects.csv` has a header row and 3 data rows, and the result object reports 3 exported items and the file path

#### Scenario: Unknown extension
- **WHEN** the user exports to `./projects.txt` without `-Format`
- **THEN** the command stops before connecting, naming the supported formats

### Requirement: Export is read-only towards SharePoint
The export SHALL NOT create, change or delete any item, field, list, user, group or term in SharePoint. It SHALL NOT add users to the site.

#### Scenario: No write calls
- **WHEN** a list with person, lookup and managed metadata fields is exported
- **THEN** no SharePoint write operation is called

### Requirement: Existing files are kept
The command SHALL stop before connecting when the target file exists, unless `-Force` is given. It SHALL write the file only after all items were read and formatted, so a failed export leaves no partial file.

#### Scenario: File exists
- **WHEN** `./projects.csv` exists and the user exports to it without `-Force`
- **THEN** the command stops with an error naming the file, and the file is unchanged

#### Scenario: Read fails
- **WHEN** reading the items fails after the first page
- **THEN** the command stops with an error and no export file is written

### Requirement: Exported fields
By default the export SHALL contain every field of the list that the importer can write, in the list's field order. With `-Fields`, it SHALL contain exactly the named fields, by internal or display name, in the given order, read-only fields included. An unknown name SHALL stop the command before any item is read.

#### Scenario: Default fields
- **WHEN** the list has the writable fields `Title`, `Budget` and `Owner` and the read-only fields `ID` and `Modified`
- **THEN** the file has the columns for `Title`, `Budget` and `Owner` only

#### Scenario: Selected fields
- **WHEN** the user passes `-Fields ID, Title`
- **THEN** the file has exactly the columns for `ID` and `Title`, in this order

#### Scenario: Unknown field
- **WHEN** the user passes `-Fields Title, Colour` and the list has no field `Colour`
- **THEN** the command stops before reading items, naming `Colour`

### Requirement: Column headers
Each column SHALL be headed by the field's display name. It SHALL use the internal name instead when another exported field has the same display name, or when the display name equals the internal name of another field of the list.

#### Scenario: Display name
- **WHEN** the field `Title` has the display name `Project name`
- **THEN** its column is headed `Project name`

#### Scenario: Ambiguous display name
- **WHEN** two exported fields `Code` and `Code0` both have the display name `Code`
- **THEN** their columns are headed `Code` and `Code0`, their internal names

### Requirement: Items from a view
With `-View`, the export SHALL contain the items the named list view shows, in its sort order, and the view's fields unless `-Fields` is given. Without `-View`, it SHALL contain all items, ordered by ID. Items SHALL be read in pages, so lists above the list view threshold can be exported.

#### Scenario: View
- **WHEN** the user exports with `-View "Open projects"` and that view shows 2 of the 5 items with the columns `Title` and `Status`
- **THEN** the file has 2 data rows with the columns `Title` and `Status`

#### Scenario: Unknown view
- **WHEN** the user passes `-View Archive` and the list has no such view
- **THEN** the command stops before reading items, naming the view

### Requirement: Round-trip value forms
Each value SHALL be written in a form that `Import-SPListData` with default options reads back to the same SharePoint value in the same list:
- text, choices: as stored;
- numbers, currency: culture-independent decimal without grouping;
- booleans: `true` or `false`;
- dates: ISO 8601 in the site's time zone, with an offset only for a local time that occurs twice; date only for date-only fields;
- URLs: `address, description`, or the address alone when they are equal.

#### Scenario: Number and date
- **WHEN** an item has the budget 1234.5 and the due date-time 2024-03-01 09:30 (site time zone Berlin)
- **THEN** the file holds `1234.5` and `2024-03-01T09:30:00`

#### Scenario: Re-import
- **WHEN** a list is exported to CSV and that file is imported as a dry run into the same list
- **THEN** every exported field maps to itself, and every record's converted values equal the item's values

### Requirement: People, lookups and terms
Person values SHALL be written as the person's e-mail address, or login name when there is none, and site groups as their title. Lookup values SHALL be written as the value of the lookup's shown field. Managed metadata SHALL be written as the term's full path of default labels, separated by ` > `, or as the term GUID when the term is no longer in the term set.

#### Scenario: Person and term
- **WHEN** an item has the owner Adele Vance (adele.vance@contoso.example.com) and the location term Berlin under Europe > Germany
- **THEN** the file holds `adele.vance@contoso.example.com` and `Europe > Germany > Berlin`

#### Scenario: Removed term
- **WHEN** an item's term was deleted from the term set
- **THEN** the file holds the term's GUID, and the result has the warning `export-term-not-found` for the field

### Requirement: Multi-value fields
In CSV and XLSX, the items of a multi-value field SHALL be joined with `-MultiValueDelimiter` (default `;`). In JSON, they SHALL be an array. A CSV or XLSX item that contains the delimiter SHALL be written unchanged, with the warning `export-delimiter-in-value` naming the field and the item ID.

#### Scenario: MultiChoice in CSV and JSON
- **WHEN** an item has the colors `Red` and `Blue`
- **THEN** the CSV cell is `Red;Blue` and the JSON property is `["Red", "Blue"]`

### Requirement: Rich text
A rich-text Note SHALL be written as plain text: line breaks for line and paragraph ends, character references decoded, other markup removed. The result SHALL have the warning `export-rich-text-flattened` once per field.

#### Scenario: Rich text
- **WHEN** a rich-text note holds `<p>First</p><p>A &amp; B</p>`
- **THEN** the file holds `First` and `A & B` on two lines

### Requirement: File formats
CSV SHALL be comma-separated, UTF-8 with BOM, with a header row. XLSX SHALL have one worksheet with a header row, number and boolean cells for those types, and text cells for every other value, dates included (in their round-trip form, because a date cell has no time zone); no cell SHALL be a formula. JSON SHALL be UTF-8, a root array with one object per item, property names as the column headers, numbers and booleans as JSON values, and empty values as `null`.

#### Scenario: JSON types
- **WHEN** an item with the budget 1234.5, the flag `true` and no due date is exported to JSON
- **THEN** its object holds `1234.5` and `true` as JSON number and boolean, and `null` for the due date

### Requirement: Export result
The command SHALL return an object with the file path, the format, the site, the list, the view, the exported columns with their fields, the number of exported items and the warnings. Values SHALL NOT be written to the console, logs or the result's warnings.

#### Scenario: Result
- **WHEN** an export of 120 items to XLSX completes
- **THEN** the result has the path, the format `xlsx`, 120 exported items and the column list
