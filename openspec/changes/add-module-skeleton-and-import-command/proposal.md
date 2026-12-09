# Proposal

## Why

Every pipeline stage (sources, schema discovery, mapping, conversion,
validation, writing, reporting) needs a home and a single entry point that
wires them together. req-de.md §4 sketches a loose `Import-List.ps1` script
and §11 defines what "V1 done" means for a user. Neither has a testable
contract yet. Without one, each stage change would invent its own parameter
names and orchestration order.

## What Changes

- A PowerShell module `SPListImport` with a manifest, exporting one public
  cmdlet: **`Import-SPListData`**.
- **Deviation from req-de.md §4:** the entry point is an exported cmdlet in
  a module, not the script `Import-List.ps1`. A cmdlet gives tab completion,
  `Get-Help`, `-WhatIf`/`-Confirm`, and pipeline-friendly result objects, and
  it can be called from other scripts without dot-sourcing.
- Parameters: source path, target site URL or an existing PnP connection,
  target list, profile path, per-run source and mapping options that
  override the profile, `-Execute`, report output path.
- Parameter precedence: command line > import profile > built-in defaults.
- A fixed orchestration order: read → schema discovery → mapping →
  conversion → validation → (write, only with `-Execute`) → report. Each stage
  lives in its own module (§10.3 separation of concerns).
- A result object with counts per record outcome status (`Empty`, `Invalid`,
  `Valid`, `Created`, `Failed`, `Unknown`) and the report path.
- Non-interactive use: the cmdlet never prompts unless confirmation of a
  real import is required, and that prompt can be suppressed explicitly.
- The req-de.md §11 V1 definition of done becomes an end-to-end requirement
  set that later changes must satisfy together.

Out of scope: the behavior of the individual stages. Those are specified by
`source-adapters`/`tabular-sources`, `sharepoint-connection`,
`schema-discovery`, `column-mapping`, `value-conversion`, `field-resolvers`,
`record-validation`, `dry-run`/`import-execution` and `import-reporting`.
Also out of scope: the profile file format (`import-profiles`), a GUI
(req-de.md §8 Phase 4), and publishing to the PowerShell Gallery.

## Capabilities

### New Capabilities

- `import-command`: the public `Import-SPListData` cmdlet, covering its
  parameters, option precedence, stage orchestration order, result object,
  non-interactive behavior and the V1 end-to-end acceptance flow.

### Modified Capabilities

None.

## Impact

- Implements req-de.md §4 (module layout, adapted: `src/Readers/` →
  `src/Sources/` per `add-source-adapter-architecture`, and the entry
  script → exported cmdlet) and §11 (V1 definition of done). It supports
  §10.3 (separation of concerns) and §10.8 (implementation independence: the
  result object and option names are plain data).
- Code: `src/SPListImport.psd1`, `src/SPListImport.psm1`, the folders
  `src/Core`, `src/Sources`, `src/Converters`, `src/SharePoint`,
  `src/Reporting`, and `tests/Unit/` scaffolding with PnP mocks.
- Every other change plugs its stage into the orchestration defined here.
- **Safety guarantees:** this change establishes the entry-point side of
  them. Without `-Execute` no write stage runs (dry run is the default), and
  `-Execute` needs ShouldProcess confirmation. Details are in
  `add-import-safety-guarantees`. No guarantee is weakened.
