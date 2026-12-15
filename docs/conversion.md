# Value conversion

After the [column mapping](mapping.md), every source value is converted to
what its target field needs. The field's SharePoint type decides the rules;
nothing depends on the source format, so the same value converts the same
way from XLSX, CSV or TSV. Normative behavior: the
[`value-conversion` spec](../openspec/specs/value-conversion/spec.md).

A value that cannot be converted never stops the run. It becomes an issue on
its record: an **error** makes the record invalid, so it is not written; a
**warning** is reported, and the record is written. Messages never contain
the source value. Reports show it only with `-IncludeValuesInReport`.

`Export-SPListData` writes list items in exactly the forms these rules
accept, so an exported file converts back to the same values with the
default settings: see [Value forms](export.md#value-forms) in the export
docs.

## Settings

| Profile option (parameter) | Default | Used for |
|---|---|---|
| `options.culture` (`-Culture`) | `invariant` | number notation, currency symbol, culture date patterns, month names |
| `options.dateFormats` (`-DateFormats`) | none | .NET date patterns tried first, in order, e.g. `dd.MM.yyyy` |
| `options.multiValueDelimiter` (`-MultiValueDelimiter`) | `;` | splits text values for multi-value fields |

The site's time zone comes from SharePoint (see
[the SharePoint connection doc](sharepoint-connection.md#site-time-zone)), not from the computer
running the import.

## Rules for every field type

- **Empty is no value.** An empty cell (null) gives no issue, and the field
  is left out of the new item, so SharePoint applies the field's default.
  Whether a required field may be empty is checked by record validation.
- **One value per single-value field.** A list with one item is converted as
  that item; a longer list is the error `multiple-values-not-allowed`.
- **Multi-value fields** (MultiChoice) take a list, or text split at the
  delimiter: `Red; Blue;` gives `Red` and `Blue`. Items are trimmed and empty
  items dropped. A repeated item is kept once, with the warning
  `duplicate-value-removed`. With `options.sharePointExportValues`
  (`-SharePointExportValues`), text that contains `;#` is split there
  instead, as a SharePoint list export writes it: `Red;#Blue` gives `Red`
  and `Blue`. Without the option it is split at `;` and gives `Red` and
  `#Blue`.
- **Unsupported types** (no converter, for example Geolocation or Location)
  are listed in the dry run's field overview. Column mapping never matches
  such a field automatically and stops the run on a manual mapping to one.
  Should a value still reach conversion, it is the error
  `unsupported-field-type`.

## Per field type

### Text and Note

Text is written as it is. Other values are written culture-independently:
the number 1234.5 as `1234.5` (no grouping), booleans as `true`/`false`, a
date at midnight as `2024-03-01`, other date-times as
`2024-03-01T09:30:00`.

- **Text** (single line): a line break is the error `text-line-break`.
  With `options.sharePointExportValues`, line breaks and spaces at the start
  or end of a text value are removed first, with the warning `text-trimmed`
  (an export often ends a value with a line break). A line break inside the
  text is still `text-line-break`.
- **Note** (multiple lines): line breaks are kept. In a **rich-text** Note,
  the text is HTML-encoded and line breaks become `<br>`, so `a < b` shows as
  `a < b` and is never read as markup.

### Number, Integer, Currency

Numbers from XLSX cells are taken as they are. Text is parsed with the
`culture`'s separators, strictly:

| Value | Culture | Result |
|---|---|---|
| `1.234,56` | `de-DE` | 1234.56 |
| `1,234.56` | `invariant` | 1234.56 |
| `1,5` | `invariant` | error `number-invalid` (never 15) |
| `1,2,3` | `invariant` | error `number-invalid` |
| `12,50 €` (Currency field) | `de-DE` | 12.5 |
| `45%` (Number field shown as percentage) | any | 0.45 |

- A group separator is accepted only between correct groups of three digits.
  Exponents (`1e5`) are not accepted.
- The currency symbol is accepted only on Currency fields, and the percent
  sign only on Number fields shown as percentage.
- **Integer** fields accept whole numbers only: `2.5` is the error
  `number-not-integer`.
- SharePoint stores numbers with **15 significant digits**. A longer number
  (`1234567890.1234567`) is rounded (`1234567890.12346`) with the warning
  `number-precision-lost`.

### Boolean (Yes/No)

Accepted, in any case and with any culture: `true`, `false`, `yes`, `no`,
`1`, `0`, `ja`, `nein`, and the numbers 1 and 0. Anything else (`maybe`,
`x`, `oui`) is the error `boolean-invalid`.

### DateTime

**Parsing.** Date-times from XLSX cells are taken as they are. Text is tried
in this order:

1. each `dateFormats` pattern, in order (month names in the `culture`);
2. ISO 8601: `2024-03-01`, `2024-03-01T09:30`, `2024-03-01 09:30:15`,
   optionally with an offset (`Z`, `+02:00`);
3. only if no `dateFormats` are set: the culture's short date and short
   date-time patterns (`01.03.2024`, `01.03.2024 09:15` for `de-DE`).

Anything else is the error `date-invalid`. Numbers are never read as Excel
serial dates: `45352` from a CSV file is `date-invalid`. (The XLSX reader
already turns real date cells into dates.)

**Time zone.** A value without an offset is the wall-clock time in the
**site's** time zone: `2024-03-01 09:00` on a Berlin site shows as 09:00 in
SharePoint. A value with an offset is that exact instant. Around daylight
saving time changes:

- a local time that does not exist (`2024-03-31 02:30` in Berlin) is the
  error `date-invalid-local-time`;
- a local time that occurs twice (`2024-10-27 02:30` in Berlin) uses the
  earlier one, with the warning `date-ambiguous-local-time`.

**Date-only fields** take the calendar date as written and ignore an offset:
`2024-03-01T00:00:00Z` on a New York site shows as 2024-03-01. A time other
than midnight is the error `date-has-time`.

**Range.** Dates before 1900-01-01 or after 8900-12-31 are the error
`date-out-of-range`.

### Choice and MultiChoice

A value matches a choice when they are equal after trimming, ignoring case,
and the field's own spelling is written: `in progress` becomes
`In Progress`. A value that matches no choice is:

- written as given, with the warning `choice-fill-in`, if the field allows
  fill-in values;
- otherwise the error `choice-invalid`. On a MultiChoice field, each
  unmatched item is its own error (`Red;Green` with the choices `Red` and
  `Blue` reports `Green`), and the field is not written.

### Hyperlink (URL)

The value is `address` or `address, description`, split at the first comma
followed by a space, so the description may contain commas:
`https://contoso.sharepoint.com/sites/projects, Project site`. Without a
description, the address is shown. The address must be an absolute `http`,
`https` or `mailto` address of at most 255 characters; anything else
(`/sites/projects`, `ftp:`, `file:`) is the error `url-invalid`.

## Issue codes

| Code | Severity | Field types |
|---|---|---|
| `unsupported-field-type` | Error | types without a converter |
| `multiple-values-not-allowed` | Error | single-value fields |
| `duplicate-value-removed` | Warning | multi-value fields |
| `text-line-break` | Error | Text |
| `text-trimmed` | Warning | Text (with `sharePointExportValues`) |
| `number-invalid` | Error | Number, Integer, Currency |
| `number-not-integer` | Error | Integer |
| `number-precision-lost` | Warning | Number, Currency |
| `boolean-invalid` | Error | Boolean |
| `date-invalid` | Error | DateTime |
| `date-invalid-local-time` | Error | DateTime |
| `date-ambiguous-local-time` | Warning | DateTime |
| `date-has-time` | Error | DateTime (date only) |
| `date-out-of-range` | Error | DateTime |
| `choice-invalid` | Error | Choice, MultiChoice |
| `choice-fill-in` | Warning | Choice, MultiChoice |
| `url-invalid` | Error | URL |

Person, lookup and managed metadata fields are resolved against SharePoint;
their value forms and issue codes are in [resolvers.md](resolvers.md).
Required values, lengths, ranges and unique values are checked afterwards by
[record validation](validation.md).
