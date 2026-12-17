# Design

## Context

See proposal.md (Why). Relevant current state:

- `Resolve-ImportTargetList` (`src/SharePoint/Connection.ps1`) throws
  `ListNotFound` when the list is missing. `Get-ImportTargetSchema`
  (`src/SharePoint/SchemaDiscovery.ps1`) turns every `Get-PnPField` result
  into a field descriptor with `ConvertTo-ImportFieldDescriptor`. Mapping,
  conversion and validation only ever see these descriptors and
  `$Context.Schema`.
- Source adapters deliver neutral values: strings from text formats, and
  `[decimal]`, `[bool]`, `[datetime]` and `[object[]]` where the format
  types natively (XLSX cells, JSON, XML with typed options). The
  `source-adapters` requirement "No type inference from text" forbids
  inference inside adapters.
- Converters (`src/Converters/`) are pure functions of value, field
  descriptor and conversion settings, registered per `TypeAsString`.
- The profile validator uses JsonSchema.Net (bundled with PowerShell) and
  reports all errors with JSON pointers (`src/Core/ImportProfile.ps1`).
- Name normalization and transliteration exist in
  `src/Core/MappingEngine.ps1` and `src/Core/MappingAssistance.ps1`.

## Goals / Non-Goals

**Goals:**

- Discovery is a pure, offline stage over records, testable without PnP.
- The planned schema is indistinguishable from a discovered one for the
  mapping, conversion and validation stages: no `if (planned)` branches
  there.
- The definition file is portable (JSON + JSON Schema), so a later .NET
  port or another tool can read and write it.

**Non-Goals:**

- Statistical or ML-style type guessing, sampling, or confidence scores.
  The rules are deterministic and strict.
- Transactional creation. SharePoint offers none for list + fields.

## Decisions

### D1 Discovery reuses the converters as the oracle

For each candidate type, discovery builds a synthetic field descriptor
(for example `Number` with no percentage, `DateTime` with `DateOnly`
false) and calls the registered converter on every distinct non-empty
value of the field. A type fits when no value yields an error issue
(warnings such as `number-precision-lost` do not disqualify). The
candidates are tried in the precedence order of the spec. Extra
pre-checks that converters do not make are applied first: leading zeros
and a leading `+` reject `Number`; numbers reject `DateTime`; for
`Boolean`, a column whose values are all `0`/`1` has already been taken
by `Number`.

*Why:* "inferred types match conversion" then holds by construction, also
when converter rules change later. *Alternative:* separate regex-based
detectors. Rejected: they drift from the converters, and the dry run
would show validation errors for a type discovery proposed.

Distinct values are tested once each (a `HashSet` per field), so large
files with repeated values stay cheap. All records are already in memory
after the read stage.

### D2 Discovery output model

`Get-ImportFieldProposal` returns, per source field in source order:
`SourceField`, `Type` (or `$null` = not creatable), `Settings`
(`Decimals`, `DateOnly`, `Choices`, `MaxLength`), `Counts`
(`NonEmpty`, per candidate type: values that fit), and `Notes`
(stable codes plus value-free messages: `discovery-near-miss`,
`discovery-no-values`, `discovery-too-many-choices`,
`discovery-builtin-name`). The near-miss note names the candidate type
with the highest fit count above 50 %.

### D3 List definition file

`schemas/list-definition.schema.json`, `version: 1`:

```json
{
  "version": 1,
  "title": "Projects 2027",
  "url": "Projects2027",
  "description": "Imported from projects.xlsx",
  "titleField": "Project name",
  "fields": [
    { "source": "Budget", "displayName": "Budget", "internalName": "Budget",
      "type": "Number", "decimals": 2 },
    { "source": "Start", "displayName": "Start", "internalName": "Start",
      "type": "DateTime", "dateOnly": true },
    { "source": "Status", "displayName": "Status", "internalName": "Status",
      "type": "Choice", "choices": ["Open", "Closed"] }
  ]
}
```

Type-specific keys are allowed only on their types (`if`/`then` in the
schema). `required` is not part of version 1: every created field is
optional, so a dry run never fails on missing values for a field the
user did not ask to be required. Notes from discovery are written as a
sibling `"notes": [...]` array per field, which the schema allows and the
import ignores, so the user sees them while reviewing.

Validation reuses the profile validator's JsonSchema.Net code path and
error formatting (factor out the shared part of
`src/Core/ImportProfile.ps1` instead of copying it), plus rule checks the
schema cannot express (unique display and internal names, internal name
pattern, title match with `-List`).

### D4 Planned schema through the normal descriptor path

`New-ImportPlannedSchema` turns the definition into objects shaped like
`Get-PnPField` results (`InternalName`, `Title`, `TypeAsString`,
`Required`, `ReadOnlyField`, `Choices`, `DisplayFormat`, ...) and passes
them through `ConvertTo-ImportFieldDescriptor`. The built-in fields of a
generic custom list (`Title`, `ID`, `Created`, `Modified`, `Author`,
`Editor`, `Attachments`, `ContentType`, ...) come from a data file
`src/SharePoint/GenericListFields.psd1`, so mapping excludes and reports
them exactly as for a real list. `Title` gets the title field's display
name and `Required = $false` when no title field is used.

`$Context.Schema` gets `List = @{ Id = $null; Title; ItemCount = 0 }`
and a new `Creation` member (`Planned`, `Definition`, outcomes). The site
time zone is read as today (`Get-PnPWeb`), so date conversion in the dry
run is exact.

*Why:* mapping, conversion and validation stay untouched. *Alternative:*
a separate descriptor builder. Rejected: two sources of truth for what a
field descriptor contains.

### D5 Where the engine branches

`Get-ImportTargetSchema` catches `ListNotFound` from
`Resolve-ImportTargetList` only when `-CreateList` is set, checks
`ManageLists` on the web (`Get-PnPWeb -Includes EffectiveBasePermissions`)
and the URL (`Get-PnPList -Identity "Lists/<url>"`), and builds the
planned schema. The definition comes from `-ListDefinition` (read and
validated in the pre-connection checks) or from discovery over
`$Context.Records` (already read, D1).

In `Invoke-ImportPipeline`, after `ShouldProcess` returns true and before
`Start-ImportJournal`/`Write-ImportRecord`, a new
`New-ImportTargetList` step runs when `Schema.Creation.Planned`:

1. Stop if no record is `Valid` (nothing is created).
2. `New-PnPList -Title -Url -Template GenericList`.
3. For each field: `Add-PnPFieldFromXml` with generated field XML
   (`Name`/`StaticName` = internal name, `DisplayName`, type attributes:
   `Decimals`, `Format="DateOnly"`, `<CHOICES>`, `RichText="FALSE"`,
   `NumLines`), then add it to the default view. Generating XML instead of
   `Add-PnPField -Type` gives exact control of the internal name and the
   type settings in one call.
4. `Title`: `Set-PnPField` for display name and `Required`.
5. Re-run `Get-ImportTargetSchema` for the created list and compare it to
   the plan (D6). Records keep their converted values: the internal
   names and types are equal, so conversion results stay valid.

The confirmation text adds "create list '<title>' with <n> field(s) and"
before the item counts.

### D6 Read-back comparison and partial failure

Every created field is recorded with `Created`/`Failed` and the error
message (no values). The first failure stops field creation. Read-back
compares internal name and `TypeAsString` (plus `DisplayFormat` for
dates). Any failure or mismatch sets the run to `Aborted` with
`ListCreationIncomplete`; no item is written; the list stays. The report
explains the two ways on: delete the list in SharePoint and run again, or
add the missing field by hand and run again without changes (the list
now exists, so the run imports into it).

*Alternative:* delete the list on failure. Rejected: the importer never
deletes (safety guarantees), and an automatic delete of the wrong list
would be the worst outcome.

### D7 Internal names and URL

`ConvertTo-ImportInternalName` reuses the mapping assistance
transliteration (`ä→ae`, `ß→ss`, ...), removes everything but ASCII
letters and digits, joins words in PascalCase, prefixes `F` when the
result starts with a digit, cuts to 32 characters, and appends `1`, `2`,
... for collisions with other fields or with the generic list's built-in
names (case-insensitive). The list URL segment uses the same function on
the title.

### D8 New-SPListDefinition

A second command in `src/SPListImport.psm1` with the source parameters
of `Import-SPListData` (`-Path`, `-Format`, `-Worksheet`, `-HeaderRow`,
`-Delimiter`, `-Encoding`, `-RecordPath`) and the conversion options that
discovery needs (`-Culture`, `-DateFormats`). It runs
`Assert-ImportSource`, `Read-ImportSource` and discovery, returns an
`SPListImport.ListDefinition` object, and with `-OutFile` writes UTF-8
JSON through a temporary file and a move (like the export). The title
defaults to the source file's base name.

### D9 Report

`schemas/import-report.schema.json` gains an optional `listCreation`
object: `planned`, `created`, `title`, `url`, `id`, `fields[]` with
`internalName`, `displayName`, `type`, `outcome`, `message`. The result
object gets a `ListCreation` property of the same shape. Choices appear
in the definition, not in the report.

## Risks / Trade-offs

- [Strict rules give `Text` for one bad value] → the near-miss note names
  the type and counts, and the user edits the definition or fixes the
  data. Strictness is what lets the dry run show no conversion errors.
- [`0`/`1` columns become `Number`, not `Boolean`] → documented; the user
  changes the type in the definition.
- [Discovery over the whole file costs time on large sources] → only
  distinct values are tested; measured with `build/Measure-Import.ps1`
  (100 000 rows) before archive.
- [Field XML differs between SharePoint versions] → only SharePoint Online
  is supported; the integration test creates every declarable type.
- [The list remains after a partial failure] → by design (D6); the report
  and message say so and give the way on.
- [Time zone of date-only proposals] → date-only is decided on the value
  as delivered (midnight), before any time zone conversion.

## Migration Plan

Additive. Without `-CreateList` every run behaves as before, except the
`ListNotFound` message mentions `-CreateList`. Archive order:
`add-import-safety-guarantees` and `add-upsert` before this change.

## Open Questions

- Should a later version write `required` and `indexed` (for key fields
  of `upsert`) into the definition? The version field leaves room for it.
