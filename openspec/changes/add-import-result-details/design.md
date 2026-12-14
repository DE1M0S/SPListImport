# Design

## Context

At the end of every completed run, `Invoke-ImportRun`
(`src/Core/ImportEngine.ps1`) builds `$context.Output` with
`New-ImportRunOutput` (`src/Reporting/RunOutput.ps1`). That object already
holds `Counts`, `Mapping` (only the rows that write a field) and `Records`
(`Locator`, `Status`, `Action`, `ItemId`, `ChangedFields`, `Values`,
`Issues`). The dry-run console summary and the report are built from it.
The run then returns `New-ImportResult`, which copies only counts and paths.

The mapping stage (`Invoke-ImportColumnMapping`,
`src/Core/MappingEngine.ps1`) returns `Rows` for every source field (target
or none, with `Origin`) and for every writable target without a source,
plus `Issues`. The target schema (`$context.Schema.Fields`) marks each field
`Writable`.

## Goals / Non-Goals

**Goals:**

- A caller gets, as data, everything needed to show and edit a mapping and
  to preview records with their issues, after one dry run.
- No change for callers that do not ask for it.

**Non-Goals:**

- Rerunning stages without rereading the source (staged API).
- Details for aborted runs.

## Decisions

### D1: One switch, flat properties on the existing result

`-IncludeDetails` adds `Mapping`, `MappingIssues`, `TargetFields` and
`Records` as top-level properties of `SPListImport.ImportResult`. Flat
properties make `$r.Records | Out-GridView` work without an extra level.
Without the switch, the properties are absent, not empty, so the default
console view of the result is unchanged.

Alternative considered: always include them. Rejected. A run of tens of
thousands of records would keep all converted values alive in the caller's
session, and scheduled jobs that log the result object would start logging
values.

### D2: Full mapping rows

`Mapping` takes the mapping stage's `Rows` unchanged in shape:
`SourceField`, `TargetInternalName`, `TargetDisplayName`, `TargetType`,
`Origin`. Unmapped source fields and unfed writable targets are included,
because an editor has to show them. `RunOutput.Mapping` (only written rows)
stays as it is for the report.

### D3: Target fields from the schema

`TargetFields` lists the schema fields with `Writable = $true`:
`InternalName`, `DisplayName`, `Type`, `Required`. These are the fields a
mapping can point to. Fields excluded from writing are left out. Their
reasons are already in the report's field section.

### D4: Records reuse RunOutput

`Records` is `$context.Output.Records`. It has one shape for dry runs and
real imports, and it is what the report is built from. No second
projection.

### D5: Values regardless of the report opt-in

`-IncludeValuesInReport` guards *files* (report, log). The returned object
lives in the caller's session, which already has the source file. Asking
for details is the opt-in. The docs state that exporting the result (for
example `Export-Csv`, `ConvertTo-Json`) persists the values.

### D6: Not a profile option

The switch changes the output, not the import. Leaving it out of the
profile schema keeps profiles portable to a later non-PowerShell
implementation, where "return an object" may not exist. `options` already
rejects unknown keys.

## Risks / Trade-offs

- [Memory with large sources] → Opt-in only. The docs note the cost.
- [Callers rely on the exact property set] → New properties appear only
  with the switch.
- [Resume runs] → `Records` contains the records the run processed.
  Records excluded by resume are not listed, the same as in the report.
