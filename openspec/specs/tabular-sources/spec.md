# tabular-sources Specification

## Purpose

Reads tabular source files (XLSX workbooks and CSV/TSV text files) into
records of the neutral source model, so their rows can be mapped and imported
into SharePoint lists.

## Requirements

### Requirement: Supported tabular formats
The importer SHALL read `.xlsx` files as Excel workbooks, `.csv` files as comma- or semicolon-delimited text, and `.tsv`, `.tab` and `.txt` files as tab-delimited text.

#### Scenario: TSV by extension
- **WHEN** the user imports `contacts.tsv`
- **THEN** the file is read as tab-delimited text

#### Scenario: Text export from Excel
- **WHEN** the user imports `export.txt`, saved by Excel as "Unicode Text", without a format option
- **THEN** the file is read as tab-delimited text with its UTF-16 encoding detected from the byte-order mark

### Requirement: Worksheet selection
For XLSX sources, the importer SHALL read the worksheet named in the worksheet option, or the first worksheet if no option is given. If the named worksheet does not exist, reading SHALL fail and the error SHALL list the existing worksheet names.

#### Scenario: Missing worksheet
- **WHEN** the worksheet option is `Import` and the workbook only has `Sheet1` and `Data`
- **THEN** reading fails and the error lists `Sheet1` and `Data`

#### Scenario: Default worksheet
- **WHEN** no worksheet option is given
- **THEN** the first worksheet in workbook order is read

### Requirement: Header row
The header row SHALL be the first row that contains at least one non-empty cell, unless a header-row option gives its row number. Each non-empty header cell names a field. Rows above the header row SHALL be ignored.

#### Scenario: Title rows above the header
- **WHEN** a worksheet has a title in row 1, an empty row 2, and the header in row 3, and the header-row option is 3
- **THEN** the fields are taken from row 3 and data starts at row 4

#### Scenario: Header after leading empty rows
- **WHEN** rows 1 and 2 are empty and row 3 contains `Title, Amount`
- **THEN** row 3 is the header row without any option

### Requirement: Columns without header
A column with an empty header cell SHALL be ignored if it contains no values. If it contains at least one value, reading SHALL fail and the error SHALL name the column position.

#### Scenario: Data under an empty header
- **WHEN** column D has an empty header cell but a value in row 5
- **THEN** reading fails and the error names column D

### Requirement: Excel cell values
For XLSX sources, text cells SHALL become strings, numeric cells decimals, boolean cells booleans, and date-formatted cells date-times. A formula cell SHALL deliver its cached result. A cell holding an Excel error value (such as `#N/A` or `#DIV/0!`) SHALL cause a read issue for its record.

#### Scenario: Date cell
- **WHEN** a cell contains 2024-03-01 with a date number format
- **THEN** the field value is the date-time 2024-03-01, not the serial number 45352

#### Scenario: Error cell
- **WHEN** a cell in row 9 contains `#DIV/0!`
- **THEN** the record for row 9 has a read issue naming the field and the error value

### Requirement: Delimited text parsing
CSV and TSV sources SHALL be parsed so that a field enclosed in double quotes may contain the delimiter, line breaks and doubled double quotes, which stand for one double quote.

#### Scenario: Line break inside a quoted field
- **WHEN** a CSV record contains `"Line one` and `line two"` across two physical lines as one field
- **THEN** one record is delivered whose field value contains the line break

### Requirement: Delimiter selection
A delimiter option SHALL override the delimiter. Without it, TSV sources SHALL use the tab. CSV sources SHALL use whichever of comma and semicolon occurs outside quotes in the header line, and SHALL fail if both occur, asking for the delimiter option.

#### Scenario: German Excel export
- **WHEN** a `.csv` header line is `Titel;Betrag;Fällig`
- **THEN** the semicolon is used as the delimiter

#### Scenario: Ambiguous header line
- **WHEN** a `.csv` header line is `Name;City, Country`
- **THEN** reading fails and asks for the delimiter option

### Requirement: Text encoding
Delimited text SHALL be decoded by the encoding option if one is given. Otherwise a byte-order mark SHALL decide the encoding, and without one, the text SHALL be decoded as UTF-8. Invalid UTF-8 SHALL fail the read and suggest the encoding option.

#### Scenario: Legacy Windows-1252 export
- **WHEN** a CSV file saved as Windows-1252 contains `Müller` and no encoding option is given
- **THEN** reading fails with a message that suggests setting the encoding option

#### Scenario: Encoding option
- **WHEN** the same file is read with the encoding option `windows-1252`
- **THEN** the field value is `Müller`

### Requirement: Field count per record
A delimited record with fewer values than header fields SHALL deliver null for the missing trailing fields. A record with more values than header fields SHALL get a read issue.

#### Scenario: Extra value
- **WHEN** the header has 3 fields and line 12 has 4 values
- **THEN** the record from line 12 has a read issue stating the expected and actual counts

### Requirement: Tabular locators
XLSX record locators SHALL name the file, the worksheet and the worksheet row number as shown in Excel. CSV and TSV record locators SHALL name the file and the physical line number on which the record starts.

#### Scenario: Locator after a multi-line field
- **WHEN** a CSV record starting on line 4 spans lines 4 and 5, and the next record starts on line 6
- **THEN** the next record's locator shows line 6

### Requirement: Text files that are not tab-delimited
When a `.txt` file is read as tab-delimited text because of its extension and no delimiter option is set, a header line that contains no tab but contains a comma or semicolon outside quotes SHALL fail the read before any connection to SharePoint is made, and the error SHALL suggest the CSV format option or the delimiter option.

#### Scenario: Comma-separated text file
- **WHEN** the user imports `export.txt` whose header line is `Title,Amount,Due` without a format or delimiter option
- **THEN** reading fails before connecting to SharePoint and the error suggests `-Format csv`

#### Scenario: Explicit delimiter
- **WHEN** the user imports the same file with the delimiter option set to comma
- **THEN** the file is read with the comma as the delimiter

#### Scenario: Single-column text file
- **WHEN** the user imports `titles.txt` whose header line is `Title` and contains neither tab, comma nor semicolon
- **THEN** the file is read as one column `Title`
