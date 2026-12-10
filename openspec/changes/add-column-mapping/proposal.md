# Proposal

## Why

SPListImport must work without hard-coded field assignments (req-de.md §1).
The step that connects source fields to target list fields therefore decides
whether an import is correct: a wrong match silently writes data into the
wrong column. FR-04 asks for automatic matching in a fixed order, a refusal to
guess when a match is ambiguous, and manual overrides. This change specifies
that matching deterministically.

## What Changes

- **Automatic mapping** in three stages, in this order: exact internal name,
  then exact display name, then normalized name (case, whitespace,
  punctuation, diacritics and SharePoint's `_xHHHH_` escapes folded). Exact
  comparison is case-insensitive.
- **Only unambiguous matches** are applied. A source field that matches
  several target fields in the deciding stage, or a target field claimed by
  several source fields, is left unmapped and reported.
- **Manual mapping** (profile `mapping` and the `-Mapping` parameter, with the
  parameter winning) overrides the automatic result per source field. A
  mapping value of `null` explicitly ignores a source field.
- **Run-level mapping errors** stop the run before any record is converted: a
  manual mapping to a non-existent, non-writable or unsupported target, or
  two source fields mapped to the same target.
- **Coverage report**: unmapped source fields (warning), required target
  fields without a mapping (error unless the field has a default value),
  writable target fields left unmapped (information).
- The **final mapping table**, with the stage or rule that produced each row,
  is shown in the dry run.

Out of scope: fuzzy matching and interactive mapping (`add-mapping-assistance`,
Phase 3), mapping one source field to several targets, combining several
source fields into one target, computed or constant values, nested field paths
for XML/JSON, and value conversion.

## Capabilities

### New Capabilities

- `column-mapping`: deciding which source field is written to which target
  field, automatically and by manual override, and reporting the mapping and
  its gaps.

### Modified Capabilities

None.

## Impact

- Fully covers req-de.md **FR-04** points 1-3, "ambiguous columns are not
  imported automatically" and "manual mapping must be possible". FR-04
  point 4 (fuzzy) is covered by `add-mapping-assistance`. Covers the "detected
  field mappings" bullet of **FR-07** and the §6 sentence "mapping is
  optional; without it the tool maps automatically".
- Code: `src/Core/MappingEngine.ps1` and `src/Core/MappingStage.ps1` (req-de.md §4
  named a `MappingEngine.psm1`; see the design implementation notes), with Pester unit tests
  on hand-built field descriptors and source field lists. No SharePoint access.
- Inputs: source field names from `source-adapters`
  (`Get-<Format>SourceInfo`), and field descriptors with
  writable/supported/required/default from `schema-discovery`.
- Command surface: a `-Mapping` hashtable parameter on `Import-SPListData`
  (the command is owned by `import-command`). Profile key `mapping`, whose
  values are internal names or `null` (format owned by `import-profiles`).
- Depends on `add-source-adapter-architecture` and
  `add-sharepoint-connection-and-schema-discovery`.
- **Safety guarantees:** supports validation-first. Mapping errors stop the
  run before any record is converted or written, and ambiguous matches are
  never applied. Insert-only and the dry-run default are unaffected.
