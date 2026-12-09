# Proposal

## Why

V3 adds JSON, the usual format for exports from web applications, REST APIs
saved to a file, and scripts. It is also the stepping stone to the planned
REST/JSON-endpoint source. JSON is hierarchical like XML, so it follows the
flat-field policy established by `add-xml-source-adapter` (V2). Both
formats then behave the same.

## What Changes

- New JSON source adapter for `.json` files.
- **Record selection:** by default the document's top-level array holds the
  records. A record-path option selects a nested array by property names
  (for example `export.projects`).
- **Flat field derivation:** the properties of each record object become
  fields. JSON strings, numbers, booleans and null map to the neutral kinds,
  and arrays of scalars become list values.
- **Nested content** (objects, and arrays that contain objects or arrays) is
  skipped and summarized as a warning, exactly like nested XML in V2.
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

- Goes beyond req-de.md (FR-01 lists only XLSX/CSV). This is the V3 scope
  decision of 2026-12-09.
- Code: `src/Sources/JsonSource.psm1`, a registry entry, tests and fixtures.
  It uses .NET `System.Text.Json`, with no new dependency.
- Import profiles: the `recordPath` option is reused from V2 with
  dot-separated JSON syntax.
- Depends on `add-source-adapter-architecture` (archived). It should follow
  `add-xml-source-adapter`, so the shared nested-content policy and the list
  handling in converters already exist.
- **Safety guarantees: none affected** (read-only).
