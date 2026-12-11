# Source adapters

How SPListImport reads data. Normative behavior is in the
[`source-adapters` spec](../../openspec/specs/source-adapters/spec.md).
This page explains the code.

```text
 source file --> [adapter: Read-<Format>Source] --> neutral records --> engine
                         ^
                         | chosen by
                 [SourceRegistry: extension or -Format --> format --> adapter]
```

Nothing after the adapter knows the source format. Mapping matches on field
names, converters see only neutral values, and reports show locators.

## Where the code is

| File | Purpose |
|---|---|
| [`src/Sources/SourceRecord.ps1`](../../src/Sources/SourceRecord.ps1) | record model helpers, value normalization, duplicate-name check, empty check, read statistics |
| [`src/Sources/SourceRegistry.ps1`](../../src/Sources/SourceRegistry.ps1) | format registry and the engine-facing functions |
| [`src/Sources/SourceStage.ps1`](../../src/Sources/SourceStage.ps1) | engine stage 1: source check and reading |
| `src/Sources/<Format>Source.ps1` | one file per adapter: `XlsxSource.ps1`, `CsvSource.ps1` (CSV and TSV), `JsonSource.ps1`, `XmlSource.ps1` |

## Adapter contract

An adapter provides two commands. The registry resolves them by name when it
calls them:

- `Get-<Format>SourceInfo -Path <full path> -Options <source options>` returns
  `[pscustomobject] @{ FieldNames = [string[]] (in source order); Details = [dictionary] }`.
  Mapping uses it before any record is converted.
- `Read-<Format>Source -Path <full path> -Options <source options>` emits one
  record per data record of the source, in source order, including empty
  ones. The read stage marks empty records; adapters do not drop them.

`<source options>` is the read-only `source` section of the options object
(`path`, `format`, `worksheet`, `headerRow`, `delimiter`, `encoding`,
`recordPath`).

Adapters must:

- open the source read-only and never change, lock or re-save it;
- deliver field names trimmed, and call `Assert-UniqueSourceFieldName` before
  emitting any record (duplicates compare case-insensitively);
- build records with `New-SourceRecord` and set every value with
  `Set-SourceRecordField`, which normalizes it (see below);
- deliver text-based values as strings: no guessing of numbers, dates or
  booleans from text;
- never access SharePoint and never depend on the target list.

### Adding a format

1. Add `src/Sources/<Format>Source.ps1` with the two commands.
2. Add one `Register-ImportSourceAdapter` line at the end of
   `SourceRegistry.ps1` (format, extensions, command names).

No engine change is needed. `tests/Unit/Sources/SourceRegistry.Tests.ps1`
registers a fake adapter to prove this.

## Record shape

```text
Record (PSTypeName SPListImport.SourceRecord)
  Locator : { Source: "projects.xlsx",                       # file name only
              Display: "projects.xlsx, worksheet Import, row 17",
              Parts: { worksheet: "Import", row: 17 } }       # adapter-specific
  Fields  : [ordered] name -> neutral value
  Issues  : list of { Severity: Error|Warning, Code: kebab-case, Field, Message }
  Status  : $null | Empty | Invalid | Valid | Created | Failed | Unknown
```

`Locator.Source` is the file name, not the path, so reports do not leak local
directories. Issue messages never contain the value.

## Neutral values

| Kind | PowerShell / .NET |
|---|---|
| null | `$null` (also: empty and whitespace-only strings, DBNull, empty lists) |
| string | `[string]` (not trimmed otherwise) |
| decimal | `[decimal]`; doubles are rounded to 15 significant digits, so `0.1` stays `0.1` |
| boolean | `[bool]` |
| date-time | `[datetime]` (Kind as delivered, never shifted) or `[datetimeoffset]` |
| list | `[object[]]` of non-null scalars of the kinds above |

## Read issues and errors

- **Format-level problems** (file missing, unsupported format, duplicate field
  names, undecodable file) stop the run with a terminating error, for example
  `SPListImport.DuplicateFieldName`.
- **Record-level problems** become issues on the record, and reading
  continues, so one dry run shows all problems. A value that cannot be
  represented is stored as `$null` with an issue such as
  `read-number-out-of-range`, `read-number-not-finite`,
  `read-value-unsupported` or `read-list-item-unsupported`. A record with an
  issue is invalid and is never written.

## Read statistics

After reading, `ReadStatistic` in the run context holds `Read`, `Empty`,
`WithIssues` and `Candidates` (`Read - Empty - WithIssues`), and the stage
writes them to the Information stream.

`SkippedNested` lists the paths a hierarchical source did not import
(arrays of objects, repeated nested elements, mixed content), each with its
record count. An adapter reports them in its source info as
`Details.skippedNested` (a list of `{ Name; Records }`, `Name` a field path
such as `owner.roles`); the stage warns once per path
(`source-nested-skipped`) and the report keeps them in
`source.skippedNested`. JSON and XML fill it.

Hierarchical sources name values below the record by their field path
(`owner.mail`, `owner.@id`; change add-nested-field-paths). The adapters use
two shared helpers from `SourceRecord.ps1`: `Register-SourceFieldPath`
stops the read when one name is formed in two ways (a literal `owner.mail`
and the path owner > mail), and `Test-SourcePathDelivered` decides whether
a record that skips a path gets `read-value-nested`.
