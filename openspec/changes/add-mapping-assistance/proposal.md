# Proposal

## Why

Deterministic mapping (`column-mapping`) refuses to guess, which is right,
but real files often differ from list field names in small ways: `Faellig`
vs `Fällig`, `Responsible Persn`, `Proj. Lead`. Today the user has to write a
profile by hand to bridge these gaps. req-de.md FR-04 point 4 asks for fuzzy
matching *with a suggestion that needs manual confirmation*, and Phase 3
lists interactive mapping configuration and an import preview. This change
helps users reach a correct mapping quickly without ever letting the tool
guess on its own.

## What Changes

- **Fuzzy suggestions** for source fields that `column-mapping` left
  unmapped or ambiguous: ranked target candidates by name similarity
  (including German transliteration `ae/oe/ue`). They are shown in every dry
  run and **never applied without explicit confirmation**.
- **Interactive mapping** (`-InteractiveMapping`): a console dialog that walks
  through each unresolved source field and lets the user accept a suggestion,
  choose any writable target, or ignore the field. It refuses to run in
  non-interactive hosts.
- **Import preview** (`-Preview <n>`, default 10): shows the first *n*
  candidate records with their converted target values and issues, as a
  read-only part of a dry run.
- **Save the confirmed mapping to a profile** (`-SaveProfile <path>`): it
  writes the source options and the mapping (no secrets), and never
  overwrites an existing file without confirmation.

Out of scope: a graphical UI (req-de.md Phase 4), learning from previous
imports, value-based matching (guessing a field from its content), automatic
acceptance above any similarity threshold, and editing the converted values in
the preview.

## Capabilities

### New Capabilities

- `mapping-assistance`: helping the user complete and confirm a mapping
  through similarity suggestions, interactive confirmation, a converted-value
  preview, and saving the confirmed mapping to a profile.

### Modified Capabilities

None. `column-mapping` stays deterministic. This change only feeds confirmed
manual mappings into it, through the same path as the `-Mapping` parameter.

## Impact

- Fully covers req-de.md **FR-04 point 4** (fuzzy matching with a suggestion
  that needs manual confirmation) and the **Phase 3** items "Fuzzy Matching",
  "Interaktive Mapping-Konfiguration" and "Importvorschau" (§8). It
  contributes to FR-07's "converted values" output through the preview.
- Code: `src/Core/MappingAssistance.psm1` (similarity, suggestions, dialog
  logic with an injectable prompt function for tests); preview rendering in
  the same module, reusing the conversion pipeline.
- Command surface on `Import-SPListData` (owned by `import-command`):
  `-InteractiveMapping`, `-Preview`, `-SaveProfile`. The saved profile file
  format is owned by `import-profiles`.
- Depends on `add-column-mapping`, `add-sharepoint-connection-and-schema-discovery`,
  `add-source-adapter-architecture`, and the conversion pipeline
  (`value-conversion`, `field-resolvers`, `record-validation`) for the preview.
- **Safety guarantees: none weakened.** Suggestions are never applied without
  confirmation. Interactive mode and preview only produce mappings or
  read-only output, and a real import still requires `-Execute` plus the
  ShouldProcess confirmation. Saved profiles cannot contain secrets or enable
  a real import.
