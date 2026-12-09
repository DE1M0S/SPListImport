# Design

## Context

There is no code yet. `req-de.md` §4 sketches `src/Readers/ExcelReader.psm1`
and `CsvReader.psm1` feeding the engine directly. §10 asks for modularity,
extensibility without engine changes, and implementation independence (a
possible later C# port). The motivation is in proposal.md, Why.

## Goals / Non-Goals

**Goals:**

- One adapter contract that fits tabular (V1) and hierarchical (V2 XML,
  V3 JSON) sources without changing the record model later.
- A record model that can be described without PowerShell types, so a C#
  port and the import-profile format can share it.
- Adding a source format means adding an adapter module and one registry
  entry, nothing else.

**Non-Goals:**

- Concrete readers (see the follow-up changes).
- Field paths into nested data (`owner.mail`). V2/V3 start with flat records
  (see Decisions). A path syntax is a separate later change.
- Streaming the whole pipeline end to end (see Risks).

## Decisions

### D1: Neutral value kinds map to plain .NET types

| Neutral kind | PowerShell / .NET | C# port |
|---|---|---|
| null | `$null` | `null` |
| string | `[string]` | `string` |
| decimal | `[decimal]` | `decimal` |
| boolean | `[bool]` | `bool` |
| date-time | `[datetime]`, Kind `Unspecified` unless the source states an offset | `DateTime` / `DateTimeOffset` |
| list | `[object[]]` of the non-null scalars above | `IReadOnlyList<object>` |

`decimal` rather than `double`: SharePoint Number and Currency fields are
decimal-like, and `[decimal]` of an Excel double rounds to 15 significant
digits, which removes binary noise such as `0.1 + 0.2`. Alternative rejected:
pass through whatever the source library returns. Converters would then need
to know every library's types, which breaks the boundary.

Lists exist in the model from the start, although V1 adapters never produce
them (CSV `"Red;Blue"` stays a string and is split by the MultiChoice
converter). XML repeated elements and JSON arrays need them, and adding a
kind later would break every converter's input contract.

### D2: Record shape

```text
Record
  Locator : { Source: "projects.xlsx", Display: "projects.xlsx, worksheet Import, row 17",
              Parts: { worksheet: "Import", row: 17 } }   # parts are adapter-specific
  Fields  : ordered dictionary  name -> value
  Issues  : list of { Field: name|null, Message: string }
```

In PowerShell this is a `[pscustomobject]` with an
`[ordered]` dictionary for `Fields`. `Display` is what reports show, and
`Parts` lets later features (resume, preview highlighting) address the
position in a structured way. `Source` is the file name only, not the full
path, so reports do not leak local directory structures. The full path is
kept in the run metadata.

### D3: Adapter contract and registry

Each adapter is a module under `src/Sources/` that exports two functions:

- `Get-<Format>SourceInfo -Path -Options` → field names (in order) plus
  format details. It is used by mapping before any record is converted.
- `Read-<Format>Source -Path -Options` → emits records to the pipeline.

`src/Sources/SourceRegistry.psm1` maps formats to adapters and
extensions to formats (`.xlsx` → xlsx, `.csv` → csv, `.tsv` → tsv). The
engine calls only the registry. Alternative rejected: one big `switch` on
the extension inside the engine (req-de.md §5 does that for converters). It
breaks principle 7 and makes every new format an engine change.

### D4: Read issues instead of exceptions for record-level problems

Format-level problems (file missing, wrong encoding, duplicate headers)
throw and stop the read. Record-level problems become `Issues` on the record,
and reading continues, so a single dry run shows *all* problems at once
(FR-06 "detect errors before the import starts").

### D5: Empty and whitespace-only strings become null in the adapter

This keeps the "is this field empty?" decision in one place, and it matches
req-de.md §5's `Convert-SharePointValue`, which already treats `""` as null.
Trade-off: a source cannot import a deliberate single space. That is
acceptable for SharePoint lists, where such a value is indistinguishable from
empty in the UI.

### D6: Duplicate field names compare case-insensitively

SharePoint display names and internal names are matched case-insensitively
by the mapping (FR-04). `Title` and `title` in one source could therefore
never be mapped unambiguously, so the adapter refuses early.

## Risks / Trade-offs

- [Validation-first needs all records before the first write, but streaming
  adapters emit one record at a time] → the engine buffers records (or
  validation results) until validation completes. For V1 file sizes (tens of
  thousands of rows) memory is fine. True streaming with a two-pass read is
  deferred until REST/SQL sources exist.
- [Date-time Kind `Unspecified` meets SharePoint's UTC storage and the site's
  regional time zone] → the time-zone policy belongs to the DateTime converter
  change, not here. Adapters must not shift times.
- [`[decimal]` cannot hold values beyond ±7.9e28] → such a value becomes a read
  issue (D4), not a silent overflow.

## Migration Plan

None. This is greenfield code.
