# Proposal

## Why

JSON (V2) and XML (V3) sources skip nested content with a
`source-nested-skipped` warning. Real exports nest simple values all the time
(`"owner": {"mail": ...}`, `<owner><mail>...</mail></owner>`,
`<amount currency="EUR">`), so users must flatten their files with `jq` or
XSLT before importing. Both adapter designs deferred "nested field paths" to
one shared change, so JSON and XML get the same path syntax. That change is
this one.

## What Changes

- **Nested values become fields, automatically.** Every value below a record
  that is not inside an array of objects becomes a field named by its
  path from the record: `owner.mail`, `owner.address.city`. No option is
  needed. Automatic column matching applies to these names like to any
  other (`owner.mail` normalizes to `ownermail` and so matches a list field
  `Owner Mail` or `OwnerMail`). Manual mapping and profiles use the path as
  the source field name: `-Mapping @{ 'owner.mail' = 'OwnerMail' }`.
- **One path syntax for both formats:** names joined by dots. XML attributes
  keep their `@` prefix at any level: `owner.@id`, `amount.@currency`.
- **Lists keep working at any depth:** an array of scalars (JSON) or a
  repeated text-only element (XML) inside a nested object becomes a list
  field (`owner.tags`).
- **Still not imported:** arrays of objects or arrays (JSON), repeated
  elements that have child elements (XML) and XML mixed content (text and
  elements in one element). They are skipped and reported with the existing
  `source-nested-skipped` warning and `source.skippedNested`, which now
  names the path (`history`, `project.phase`).
- **XML attributes of child elements** (`<amount currency="EUR">12</amount>`),
  ignored silently until now, become fields (`amount.@currency`).
- **BREAKING (behavior):** a JSON or XML source with nested objects now
  delivers more source fields than before. Existing mappings and profiles
  keep working; the new fields are matched automatically or reported as
  `unmapped-source-field` warnings, which do not block an import. A list
  field whose normalized name equals a nested path (`OwnerMail`) is now
  filled where it was empty before.
- `read-value-nested` (a property that is a value in some records and nested
  in others) is no longer raised for objects, because both shapes are now
  imported (`owner` and `owner.mail`). It stays for arrays of objects.

Out of scope:

- Array indexes and wildcards in paths (`history[0].at`, `history.*.at`):
  arrays of objects stay skipped.
- Joining several nested values into one field, or any expression syntax.
- An option to turn flattening off. The record path (`-RecordPath`) keeps
  its format-specific syntax (dots for JSON, slashes for XML), which is
  already released.
- Addressing a property whose name contains a dot separately from a path
  (`"owner.mail"` as a literal key and `owner` → `mail` collide; see
  design).
- Tabular sources (no nesting) and target-side paths.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `source-adapters`: new requirement for the shared field-path syntax of
  hierarchical sources and its collision rule.
- `json-source`: nested objects are flattened into path fields; arrays of
  objects or arrays remain skipped; the field union and the
  `read-value-nested` rule follow.
- `xml-source`: child elements with child elements are flattened into path
  fields, attributes at any level become `@` fields; repeated nested
  elements and mixed content remain skipped.

Historical requirement: goes beyond req-de.md FR-01 (XLSX/CSV only), as the
JSON and XML changes did. `column-mapping`, `import-profiles` and
`value-conversion` are unchanged: a path is an ordinary source field name.

## Impact

- Code: `src/Sources/JsonSource.ps1`, `src/Sources/XmlSource.ps1` (flattening
  and the skipped-content counts); no engine, mapping or schema change.
  `Details.skippedNested`, the warning and `source.skippedNested` keep their
  shape.
- Docs: `docs/sources/json.md`, `docs/sources/xml.md` (the `jq` workaround
  goes), `docs/mapping.md` (paths as source names), README.
- Tests and fixtures for both adapters; the end-to-end test gains a nested
  value written to a list field from JSON and XML alike.
- Resume: a report written before this change lists the same records (the
  locators are unchanged), so resuming an earlier run still selects the
  right records. Its source-option check is unaffected.
- **Safety guarantees: none affected.** Reading stays read-only; every new
  field goes through the same mapping, conversion and validation before any
  write, and dry run remains the default. The behavior change above is
  visible in the dry-run mapping table before a real import.
