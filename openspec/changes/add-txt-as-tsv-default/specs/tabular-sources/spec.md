# Spec Delta

## MODIFIED Requirements

### Requirement: Supported tabular formats
The importer SHALL read `.xlsx` files as Excel workbooks, `.csv` files as comma- or semicolon-delimited text, and `.tsv`, `.tab` and `.txt` files as tab-delimited text.

#### Scenario: TSV by extension
- **WHEN** the user imports `contacts.tsv`
- **THEN** the file is read as tab-delimited text

#### Scenario: Text export from Excel
- **WHEN** the user imports `export.txt`, saved by Excel as "Unicode Text", without a format option
- **THEN** the file is read as tab-delimited text with its UTF-16 encoding detected from the byte-order mark

## ADDED Requirements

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
