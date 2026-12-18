# Proposal

## Why

Today the target list must already exist (`ListNotFound` stops the run).
Admins who get a new data set (an Excel sheet, a CSV export, a JSON dump)
first have to build the list by hand, field by field, and guess each
column's type. That is slow and error-prone, and a wrong guess shows up
only as validation errors in the dry run. The importer already reads and
parses every source value, so it can also propose the field types and
create the list (change request of 2026-12-17).

## What Changes

- **Type discovery (offline):** a new stage infers a SharePoint field type
  for every source field from the neutral records of any source format
  (CSV, TSV, XLSX, JSON, XML). It runs after reading, never touches
  SharePoint, and uses the same parsers and options (`culture`,
  `dateFormats`) as the converters, so every inferred type converts its
  own column's values. Inferred types: `Boolean`, `Number` (with
  decimals), `DateTime` (date only or date and time), `URL`, `Text`,
  `Note`, `Choice` for text columns with few, often repeated values, and
  `MultiChoice` for multi-value fields (JSON/XML arrays). Detected choices
  allow fill-in values, so later imports with new values still succeed;
  `-NoChoiceDetection` switches the detection off. The
  rules are strict: one value that does not fit makes the column `Text`,
  and the result names the near miss ("212 of 214 values are numbers").
  Values with leading zeros (`0042`) stay `Text`.
- **List definition:** the inferred schema is a list definition, an
  implementation-independent JSON document with a shipped JSON Schema
  (`schemas/list-definition.schema.json`): list title and URL, the source
  column for `Title`, and per field the display name, internal name,
  type, and type settings (decimals, date-only, choices, max length).
  Users review and edit it before anything is created. The definition can
  also declare types that are never inferred: `Currency`, `User`,
  `UserMulti`, and set `fillIn: false` on a choice field.
- **New cmdlet `New-SPListDefinition`:** reads a source (same source
  parameters as the import) and returns the inferred definition, or
  writes it to `-OutFile`. It needs no SharePoint connection.
- **`Import-SPListData -CreateList`** (opt-in): when the target list does
  not exist, the run uses a planned schema instead of the discovered one:
  from `-ListDefinition <file>` when given, otherwise inferred in the run.
  Mapping, conversion and validation run against the planned schema, so
  the dry run shows the exact fields and the records' outcomes. With
  `-Execute`, the confirmation names the list and its fields to create;
  the list and fields are created, the real schema is read back, and the
  items are written as before.
- When the list already exists, `-CreateList` changes nothing: the run
  imports into the existing list and never adds, changes or removes a
  field (re-runs and resumes work unchanged).
- Creating a list needs the `ManageLists` permission on the site. A dry run
  warns when it is missing; an executing run stops before creating
  anything.
- The report and the result object record the planned or created list and
  its fields, and any field that could not be created.
- Docs: new `docs/list-creation.md`; README section "Create the target
  list"; `docs/safety.md` and the exported-command note in `AGENTS.md`.

Out of scope:

- Changing an existing list's schema in any way (adding missing fields,
  changing types). The list is created once; afterwards it is like any
  other target list.
- Inferring `Currency`, `User`, `Lookup` and managed metadata, and
  multi-value fields from delimited strings in text sources
  (`Red; Blue` in a CSV cell).
  `Lookup` and managed metadata cannot be declared in a definition either
  (they need a target list or term set).
- Document libraries, content types, views (other than the default view
  with the created fields), indexes, unique-value constraints, list
  templates and site creation.
- Import profiles referencing a list definition. List creation is a
  one-time step; the profile describes the repeatable import.
- Deleting a list that was created but whose fields or items failed.

## Capabilities

### New Capabilities

- `source-type-discovery`: inferring a field type and type settings for
  each source field from neutral records, the inference rules, and the
  near-miss statistics. No SharePoint access.
- `list-creation`: the list definition format and schema,
  `New-SPListDefinition`, `-CreateList` and `-ListDefinition`, the planned
  schema in the dry run, the creation order, permissions, partial failure
  and the record of the creation in the report and result.

### Modified Capabilities

`import-safety` is still a delta spec of unarchived changes
(`add-import-safety-guarantees`, rewritten by `add-upsert`). This change
is archived only after those changes.

- `import-safety` (from `add-upsert`): "Writes limited to the write mode"
  allows one schema operation: creating a list that does not exist, with
  its fields, on explicit opt-in and confirmation. Changing or deleting an
  existing list, field, content type or view stays forbidden. The
  confirmation names the list creation.
- `import-command`: new requirement "List creation in the stage order":
  the planned schema replaces schema discovery, and list creation comes
  after validation and confirmation, before the first item write. "Stage
  order" itself is unchanged.

`source-adapters` "No type inference from text" stays as it is: adapters
still deliver strings; inference is a separate stage on their output.

Historical FR ids: req-de.md §7 / §10 forbid list schema changes and name
"existing SharePoint Online lists" as the target (§1). This change deviates
from both for new lists only; existing lists keep the full guarantee.

## Impact

- Code: new `src/Discovery/` (type inference over records, definition
  building and validation); `src/SharePoint/ListCreation.ps1` (planned
  schema, `New-PnPList`, `Add-PnPFieldFromXml`, read-back);
  `Get-ImportTargetSchema` and the engine take the planned-schema path when
  the list is missing and `-CreateList` is set; `src/SPListImport.psm1`
  and the manifest export `New-SPListDefinition`. Reporting adds a list
  creation section (`schemas/import-report.schema.json`).
- New JSON Schema `schemas/list-definition.schema.json`, validated like the
  profile schema; an example definition in `examples/` is validated by
  `build/Invoke-Checks.ps1`.
- Tests: unit tests for each inference rule and source format (typed XLSX
  and JSON values as well as strings), the definition schema, the planned
  schema dry run, field XML per type, and partial failure with mocked PnP
  cmdlets. Opt-in integration test that creates a uniquely named list on
  the test site, imports into it, and leaves existing lists unchanged.
- Safety guarantees: writes limited to the write mode is extended by one
  explicit, confirmed operation (create a missing list). Dry run stays the
  default and creates nothing. Validation first holds: no list is created
  unless validation ran on all records, and no item is written to a list
  whose fields could not all be created.
