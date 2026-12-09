# Proposal

## Why

V2 adds JSON, the usual format for exports from web applications, REST APIs
saved to a file, and scripts. It is also the stepping stone to the planned
REST/JSON-endpoint source. JSON is the first hierarchical source, so this
change sets the policy for how tree-shaped data becomes flat list records.
`add-xml-source-adapter` (V3) adopts the same policy, so both formats behave
the same.

## What Changes

- New JSON source adapter for `.json` files.
- **Record selection:** by default the document's top-level array holds the
  records. A record-path option selects a nested array by property names
  (for example `export.projects`).
- **Flat field derivation:** the properties of each record object become
  fields. JSON strings, numbers, booleans and null map to the neutral kinds,
  and arrays of scalars become list values.
- **Nested content** (objects, and arrays that contain objects or arrays) is
  skipped and summarized as a warning, which XML (V3) will mirror.
- **No date inference:** ISO-8601-looking strings stay strings. PowerShell's
  `ConvertFrom-Json` converts them to `DateTime` by default; we don't.
- Duplicate property names inside a record are a read issue.
- Locators: file plus a JSON path of the record (`$.export.projects[4]`).

Out of scope: JSON Lines / NDJSON, JSON with comments or trailing commas
(JSON5), JSON Schema validation of the source, JSONPath expressions
beyond simple property paths, nested field paths (`owner.mail`), REST
endpoints (later change), files larger than available memory (see design).

## Capabilities

### New Capabilities

- `json-source`: reading JSON files into records of the `source-adapters`
  model, covering record selection, flat field derivation, scalar and list
  values, duplicate-key handling, and JSON locators.

### Modified Capabilities

None.

## Impact

- Goes beyond req-de.md (FR-01 lists only XLSX/CSV). This is the V2 scope
  decision of 2026-12-09.
- Code: `src/Sources/JsonSource.psm1`, a registry entry, tests and fixtures.
  It uses .NET `System.Text.Json`, with no new dependency.
- Import profiles get a `recordPath` option (dot-separated for JSON; XML in
  V3 reuses the key with slash-separated syntax).
- First real producer of list values, so the multi-value converters
  (MultiChoice, UserMulti, LookupMulti, TaxonomyMulti) must accept lists as
  well as delimited strings. That is already required by `source-adapters`
  "Source-independent conversion".
- Depends on `add-source-adapter-architecture` (archived) and on the V1
  converters being able to take list values.
- **Safety guarantees: none affected** (read-only).
