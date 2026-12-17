# Spec Delta

## Purpose

Infers a SharePoint field type and its settings for each field of a source
from the records the source adapters deliver, so that a list for the data
can be proposed without SharePoint access.

## ADDED Requirements

### Requirement: Inference over neutral records
Type discovery SHALL infer one field proposal per source field from the neutral records of any source format, after reading and without SharePoint access. It SHALL consider every non-empty value of the field in all records that were read; records skipped as empty do not count. Source adapters SHALL stay unchanged and SHALL NOT infer types.

#### Scenario: Same rules for every format
- **WHEN** a CSV file and an XLSX file hold the same column with the same values as text
- **THEN** type discovery proposes the same type for both

#### Scenario: No connection needed
- **WHEN** type discovery runs for a source
- **THEN** no SharePoint cmdlet is called

### Requirement: Inferred types match conversion
Type discovery SHALL test values with the same parsing rules and options (`culture`, `dateFormats`) that value conversion applies to the proposed type. A proposed type SHALL convert every non-empty value of its field without a conversion error.

#### Scenario: German numbers
- **WHEN** `culture` is `de-DE` and a column holds `1.234,56` and `7,5`
- **THEN** the proposal is `Number`, and converting both values into it gives no error

#### Scenario: Comma decimals under the invariant culture
- **WHEN** `culture` is `invariant` and a column holds `1,5` and `2,25`
- **THEN** the proposal is not `Number`

### Requirement: One misfit makes the field text
A field SHALL get a specific type only if all its non-empty values fit it. When any value does not fit, the field SHALL be proposed as `Text` or `Note`, and the proposal SHALL name the closest type that most values fit with the counts, without the values.

#### Scenario: Near miss
- **WHEN** 212 of 214 non-empty values of a column are numbers and 2 are `n/a`
- **THEN** the proposal is `Text` with the note that 212 of 214 values are numbers

### Requirement: Type precedence
When all values of a field fit several types, type discovery SHALL choose the first that fits in this order: `Number` when every value is numeric, `Boolean`, `DateTime`, `URL`, `Choice` (by the rule "Choice detection"), then `Text` or `Note`. Typed source values (numbers, booleans, date-times) SHALL fit their own type.

#### Scenario: Zeros and ones are numbers
- **WHEN** a column holds only `0` and `1`
- **THEN** the proposal is `Number`, not `Boolean`

#### Scenario: Yes and no
- **WHEN** a column holds `yes`, `No` and `1`
- **THEN** the proposal is `Boolean`

#### Scenario: Typed Excel dates
- **WHEN** an XLSX column holds date cells
- **THEN** the proposal is `DateTime`

### Requirement: Leading zeros stay text
A string value that has a leading zero before another digit, or a leading plus sign, SHALL NOT fit `Number`, so that codes, postal codes and phone numbers keep their form.

#### Scenario: Postal codes
- **WHEN** a CSV column holds `01067` and `80331`
- **THEN** the proposal is `Text`

### Requirement: Number settings
For a `Number` proposal, type discovery SHALL set the number of decimals to the largest number of fractional digits among the values, at most 5, and SHALL never propose `Integer` or `Currency`.

#### Scenario: Two decimals
- **WHEN** a column holds `12`, `3.5` and `7.25` under the invariant culture
- **THEN** the proposal is `Number` with 2 decimals

### Requirement: Date settings
For a `DateTime` proposal, type discovery SHALL propose date only when no value has a time of day other than midnight and no string value states a time, and date and time otherwise. Numbers SHALL NOT fit `DateTime`.

#### Scenario: Dates without time
- **WHEN** a column holds `2024-03-01` and `2024-03-15`
- **THEN** the proposal is `DateTime`, date only

#### Scenario: Time stated
- **WHEN** a column holds `2024-03-01 14:30` and `2024-03-02`
- **THEN** the proposal is `DateTime` with date and time

### Requirement: Text and note
A field whose values fit no specific type SHALL be proposed as `Note` when a value has a line break or is longer than 255 characters, and as `Text` otherwise.

#### Scenario: Long text
- **WHEN** one value of a text column has 400 characters
- **THEN** the proposal is `Note`

#### Scenario: Line break
- **WHEN** one value of a text column has a line break
- **THEN** the proposal is `Note`

### Requirement: Multi-value fields
A field whose source delivers lists of values SHALL be proposed as `MultiChoice` with fill-in values allowed, when it has at most 100 distinct values. Its choices SHALL be formed as for "Choice detection". With more, the field SHALL be proposed as not creatable, with a note.

#### Scenario: JSON tags
- **WHEN** a JSON property holds `["red", "blue"]` and `["blue"]`
- **THEN** the proposal is `MultiChoice` with the choices `blue` and `red` and fill-in values allowed

#### Scenario: Too many distinct values
- **WHEN** a multi-value field has 150 distinct values
- **THEN** the field is proposed as not creatable, and the note names the limit

### Requirement: Choice detection
A field that would otherwise be `Text` SHALL be proposed as `Choice` with fill-in values allowed when it has at least 20 non-empty values, at most 20 distinct values, at least 5 values per distinct value on average, and every value single-line and at most 100 characters long. Values SHALL be compared trimmed and case-insensitively.

#### Scenario: Status column
- **WHEN** a CSV column holds 300 values with the 4 distinct values `Open`, `In Progress`, `Blocked` and `Done`
- **THEN** the proposal is `Choice` with these 4 choices and fill-in values allowed

#### Scenario: Many distinct values
- **WHEN** a column holds 300 values with 80 distinct city names
- **THEN** the proposal is `Text`

#### Scenario: Small source
- **WHEN** a column holds 8 values with 3 distinct values
- **THEN** the proposal is `Text`

#### Scenario: Long repeated values
- **WHEN** a column holds 300 values with 6 distinct values, one of them 140 characters long
- **THEN** the proposal is `Text`

#### Scenario: Numbers stay numbers
- **WHEN** a column holds 300 values from `1`, `2` and `3`
- **THEN** the proposal is `Number`, not `Choice`

### Requirement: Choice spelling and order
The choices of a detected `Choice` or `MultiChoice` proposal SHALL use, per case-insensitive value, its most frequent spelling (the first seen on a tie), trimmed, and SHALL be sorted alphabetically, case-insensitively.

#### Scenario: Mixed case
- **WHEN** a detected choice column holds `open` 10 times, `Open` 50 times and `closed` 40 times
- **THEN** the choices are `closed` and `Open`, in this order

### Requirement: Detected choices are flagged
Every detected `Choice` proposal SHALL carry the note `discovery-choice-guessed`, which says that the type was guessed from repeated values and that the field may hold people or lookup values, without naming any value.

#### Scenario: Note on a guessed choice
- **WHEN** a column is proposed as `Choice`
- **THEN** its proposal has the note `discovery-choice-guessed` and the note text contains no value

### Requirement: Choice detection can be switched off
Choice detection SHALL be switched off by `-NoChoiceDetection` on `New-SPListDefinition` and on `Import-SPListData` with `-CreateList`. Fields it would have proposed as `Choice` SHALL then be `Text`. Multi-value fields SHALL stay `MultiChoice`.

#### Scenario: Switched off
- **WHEN** `New-SPListDefinition` runs with `-NoChoiceDetection` on a source with a status column of 4 distinct values in 300 rows
- **THEN** the status column is proposed as `Text`

### Requirement: Empty fields
A field without any non-empty value SHALL be proposed as `Text` with a note that the type could not be inferred.

#### Scenario: Empty column
- **WHEN** every cell of a CSV column is empty
- **THEN** the proposal is `Text` with the note that no value was found

### Requirement: Discovery output names no values
Type discovery output, notes, warnings and logs SHALL contain counts and type names only, never source values, except the choices of a `Choice` or `MultiChoice` proposal.

#### Scenario: Near-miss note
- **WHEN** a column is proposed as `Text` because of 3 values that are not dates
- **THEN** the note gives the counts and does not show the 3 values
