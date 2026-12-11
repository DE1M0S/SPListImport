# JSON sources

JSON files (`.json`, format `json`) are supported from V2. Normative
behavior: the `json-source` spec (until the change is archived, the delta spec
of [`add-json-source-adapter`](../../openspec/changes/add-json-source-adapter/)).
How adapters fit in: [`docs/architecture/source-adapters.md`](../architecture/source-adapters.md).

JSON is a tree, and a SharePoint list item is flat. The importer reads one
array of objects as the records and imports each object's properties as
fields. Values and lists of values are imported; anything nested deeper is
skipped and reported.

## Which array holds the records

By default the file's root value must be an array, and each element is one
record:

```json
[
  {"title": "Alpha", "budget": 100},
  {"title": "Beta", "budget": 250.75, "due": "2026-03-01"}
]
```

If the records sit below a wrapper object, name the way to them with
`-RecordPath` (or `source.recordPath` in a profile): property names
separated by dots, starting at the root object.

```json
{
  "export": {
    "meta": { "generated": "2026-12-11T08:00:00Z", "system": "Contoso Projects" },
    "projects": [
      { "title": "Alpha", "status": "Active" },
      { "title": "Beta", "status": "Active" }
    ]
  }
}
```

```powershell
Import-SPListData -Path ./export.json -RecordPath export.projects -SiteUrl $site -List Projects -ClientId $app
```

Everything outside the record array (here `meta`) is ignored. Property names
in the path compare case-sensitively, as in JSON itself. The path has no
wildcards, filters or array indexes, and a property name that contains a dot
cannot be addressed.

The other source options (`-Worksheet`, `-HeaderRow`, `-Delimiter`,
`-Encoding`) do not apply to JSON and are ignored. JSON files must be UTF-8
(a byte-order mark is allowed).

## Fields

- The fields are the property names of all records, in order of first
  occurrence. A record without a property gets an empty value for it, so
  optional properties are fine.
- Property names are trimmed. Two names that differ only in case (`Title` in
  one record, `title` in another) stop the read with
  `SPListImport.DuplicateFieldName`, as two such headers do in a table.

## How values are read

| JSON | Imported as |
|---|---|
| string | text, exactly as written: `"2024-03-01T00:00:00Z"` stays text and `"007"` keeps its zeros; the target field's converter interprets it |
| number | decimal with the exact digits of the file: `12.50` stays `12.50` |
| `true`, `false` | boolean |
| `null`, `""`, a string of spaces | empty |
| array of strings, numbers or booleans | a list: `["Red", "Blue"]` fills a multi-value field (choices, people, lookups, terms) the same way as `Red;Blue` in a CSV cell; `null` items are left out, and an empty array is empty |
| object, or array that contains objects or arrays | not imported (see below) |

Unlike PowerShell's `ConvertFrom-Json`, the importer never turns date-like
strings into dates and never rounds numbers.

## Nested content

A property whose value is an object (`"owner": {"mail": "..."}`) or an array
of objects or arrays (`"history": [{"at": "..."}]`) is not a field. Each such
property is named once, with the number of records it occurs in:

```text
WARNING: source-nested-skipped: The property 'owner' was skipped in 2 record(s): it holds nested content (an object or an array of objects or arrays), and only values and lists of values are imported.
```

The report lists them under `source.skippedNested` and adds a note. To import
such a value, flatten the file first, for example with `jq`:

```bash
jq '[.[] | .ownerMail = .owner.mail | del(.owner)]' nested.json > flat.json
```

If a property holds a value in some records and nested content in others,
it is a field, and each record with nested content gets the read issue
`read-value-nested`, so no value is lost silently.

## Problems in a record

These give the record a read issue: it is reported as invalid, never written,
and reading continues.

| Code | Cause |
|---|---|
| `read-record-not-object` | an element of the record array is not an object, for example `42` |
| `read-duplicate-property` | a record has the same property twice, for example `{"title": "Alpha", "title": "Beta"}` |
| `read-property-name-empty` | a record has a property named `""` |
| `read-number-out-of-range` | a number beyond about ±7.9e28 (the decimal range), also inside a list |
| `read-value-nested` | see above |

## Where records are reported

Records are located by file and JSON path, with 0-based array indexes:
`wrapper.json, $.export.projects[4]` is the fifth project. The path works
directly with tools such as `jq` (`jq '.export.projects[4]' wrapper.json`).

## Errors that stop the read

| ErrorId | Cause |
|---|---|
| `SPListImport.SourceUnreadable` | the file is not valid JSON; the message gives line and position. Comments and trailing commas are not allowed |
| `SPListImport.SourceEncodingInvalid` | the file is not valid UTF-8 |
| `SPListImport.RecordPathRequired` | the root value is not an array and no record path is given |
| `SPListImport.RecordPathInvalid` | the record path is malformed or does not lead to an array; the message says where it stops |
| `SPListImport.DuplicateFieldName` | two property names differ only in case |

## Limits

- The whole file is held in memory while it is read. Exports up to a few
  hundred MB work; larger files fail with an out-of-memory error. Split them
  first.
- Not supported: JSON Lines / NDJSON (one object per line), JSON with
  comments or trailing commas (JSON5), nested field paths such as
  `owner.mail`, and reading from a web address.

The source file is opened read-only and is never changed.
