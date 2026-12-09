# Proposal

## Why

`req-de.md` describes an Excel importer (§1, FR-01, §4 `Readers/`). The
product is now scoped more widely, as a generic *structured data to
SharePoint list* importer: XLSX/CSV/TSV in V1, XML in V2, JSON in V3, and
possibly REST or SQL sources later. If the import engine, mapping or
converters know which file format a value came from, every new format
means touching the core. We need one source-independent contract now,
before the first reader is written.

## What Changes

- Introduce a **source adapter** contract. Every data source delivers the
  same neutral record model, and nothing after the adapter knows where the
  data came from.
- Define the **neutral record model**: a source locator, ordered named
  fields, and values restricted to `null`, string, decimal, boolean,
  date-time, or a list of these scalars.
- Draw the **adapter / converter boundary**. Format-specific decoding (Excel
  date serials, file encodings, delimiters) belongs to adapters.
  SharePoint-type-specific conversion belongs to field converters. No
  adapter infers types from text.
- Add **record-level read issues** and **read statistics** (records read,
  empty records skipped, records with read issues), generalizing FR-01's
  "recognize empty and invalid records" and "count importable records".
- Generalize the FR-09 "Excel row number" to a **source locator** that every
  report and every future resume feature uses.
- **Conceptual deviation from req-de.md:** the §4 directory `src/Readers/`
  becomes `src/Sources/`, and the §1 goal "import Excel files" becomes
  "import structured data". `req-de.md` itself stays unchanged; this proposal
  records the deviation.

Concrete formats are **out of scope** for this change:
`add-tabular-source-adapters` (V1), `add-xml-source-adapter` (V2) and
`add-json-source-adapter` (V3) build on it. Also out of scope: REST/SQL
sources, field paths into nested data, transformations beyond mapping and
type conversion (no computed columns, joins or formula language), and
update/upsert.

## Capabilities

### New Capabilities

- `source-adapters`: the contract every data source fulfils, covering the
  neutral record model, source locators, read issues and statistics, format
  selection, and source-independent conversion.

### Modified Capabilities

None. No specs exist yet.

## Impact

- Implements and generalizes req-de.md FR-01 (empty/invalid record
  detection, record count) and FR-09 (row number → source locator). It
  supports §10 principles 2 (modular), 3 (separation of concerns),
  7 (extensibility) and 8 (implementation independence).
- Code: new `src/Sources/` (adapter registry and record model helpers),
  `tests/Unit/Sources/`. No SharePoint access.
- Downstream: mapping (FR-04) matches on record field names; converters
  (FR-05) accept neutral values; reporting (FR-09) prints locators.
- **Safety guarantees: none affected.** This is read-side only, and adapters
  never write to the source or to SharePoint. Read issues make a record
  invalid, which strengthens validation-first.
