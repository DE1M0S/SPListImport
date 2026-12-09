# Design

## Context

There is no code yet. req-de.md §4 sketches a folder layout and a top-level
`Import-List.ps1`. `add-source-adapter-architecture` already renamed
`src/Readers/` to `src/Sources/`. The motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- One place that defines stage order and option precedence, so stage
  changes only implement their stage.
- Stages that can be tested in isolation, with PnP mocked.

**Non-Goals:**

- Stage behavior (other changes).
- Publishing to PSGallery, signing, or a GUI.

## Decisions

### D1: Module layout

```text
src/
  SPListImport.psd1        manifest: exports Import-SPListData only,
                           RequiredModules PnP.PowerShell, ImportExcel (pinned
                           versions from build/dependencies.psd1)
  SPListImport.psm1        loads the nested modules, defines Import-SPListData
  Core/                    ImportEngine (orchestration), Options (precedence),
                           MappingEngine, ValidationEngine, ImportProfile
  Sources/                 source adapters + SourceRegistry
  Converters/              one module per field type + ConverterRegistry
  SharePoint/              connection, schema discovery, resolvers, writer
  Reporting/               report writers
```

The manifest pins `RequiredModules` with `RequiredVersion` equal to
`build/dependencies.psd1`. A unit test checks that they match, so there is
one pin and one copy that is checked against it.

### D2: Cmdlet, not script

`Import-SPListData` is an advanced function with
`[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]`.
Rejected: `Import-List.ps1` (req-de.md §4). A script cannot be discovered with
`Get-Command`, has no module-scoped state for connection and lookup caches,
and needs a path to call. The verb-noun pair uses the approved verb `Import`.
The noun `SPListData` avoids a clash with any PnP cmdlet name.

### D3: Parameter sets

| Parameter | Type | Notes |
|---|---|---|
| `-Path` | string | source file, mandatory unless the profile provides it |
| `-SiteUrl` | string | set `Url` |
| `-Connection` | PnPConnection | set `Connection`, mutually exclusive with `-SiteUrl` |
| `-List` | string | title or URL; profile key `listName` |
| `-ProfilePath` | string | JSON import profile |
| `-Format`, `-Worksheet`, `-HeaderRow`, `-Delimiter`, `-Encoding`, `-RecordPath` | | source options (override profile) |
| `-Mapping` | hashtable | source field → internal name (merged over the profile mapping, key by key) |
| `-Culture`, `-BatchSize`, `-ContinueOnError` | | conversion and write options |
| `-Execute` | switch | real import (see `add-import-safety-guarantees`) |
| `-ReportDirectory`, `-ReportFormat`, `-IncludeValuesInReport` | | report output (see `add-import-reporting`); default directory `./reports/` |
| `-ClientId`, `-Tenant`, `-CertificatePath`, `-CertificateThumbprint`, `-CertificatePassword` (SecureString), `-DeviceLogin` | | authentication (see `add-sharepoint-connection-and-schema-discovery`); command line only, never in profiles |
| `-MultiValueDelimiter`, `-DateFormats`, `-LookupKeyFields`, `-DuplicateCheckFields` | | conversion/validation options (override profile) |
| `-InteractiveMapping`, `-Preview`, `-SaveProfile` | | mapping assistance (see `add-mapping-assistance`) |
| `-ResumeFrom`, `-IncludeUnknown` | | resume a previous run (see `add-import-resume`) |

Profile keys use the names in `import-profiles`. Parameter names are
the PascalCase form of the same keys, so precedence can be computed by name.
Parameters without a profile key (authentication, `-Execute`, `-IncludeUnknown`,
report and assistance switches) are command-line only by design.

### D4: Options object

`Core/Options.psm1` builds one immutable options object:
defaults ← profile ← bound parameters (`$PSBoundParameters`, so an
explicitly passed `$false` overrides, and an unbound parameter does not).
Every stage receives this object and nothing else from the command line.
Rejected: passing parameters through each stage individually, which drifts as
options are added.

### D5: Engine as a sequence of stage functions

`ImportEngine` calls the stages in the specified order. Records flow as a
list between stages, and each record carries its issues and status (see
`record-validation` and `import-reporting`). Buffering all records is
required anyway for validation-first (see the risks in
`add-source-adapter-architecture`).

### D6: Errors

Run-level failures use `$PSCmdlet.ThrowTerminatingError` with a stable
`ErrorId` (for example `SPListImport.SourceNotFound`), so scripts can catch
them by ID. Record-level problems never throw. They become issues and statuses.

## Risks / Trade-offs

- [`RequiredModules` with exact versions blocks users who have newer
  versions installed] → acceptable for reproducibility in V1. Revisit
  (minimum versions) when publishing to PSGallery.
- [A single cmdlet with many parameters] → most users rely on profiles.
  Parameters stay one-to-one with profile keys to keep them learnable.

## Migration Plan

None. This is greenfield code.
