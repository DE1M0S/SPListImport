# Proposal

## Why

V3 extends SPListImport to XML exports, which are common from ERP, HR and
legacy line-of-business systems. The `source-adapters` contract (V1) was
designed for this. XML is the second hierarchical source after JSON (V2), so
it adopts the flat-field policy that `add-json-source-adapter` established.

## What Changes

- New XML source adapter for `.xml` files.
- **Record selection:** by default, the child elements of the document's
  root element are the records. A record-path option selects deeper record
  elements (for example `export/projects/project`).
- **Flat field derivation:** the simple child elements and attributes of a
  record element become fields. Repeated child elements with the same name
  become a list value.
- **Nested content** (child elements that have children of their own) is
  not imported. As in JSON (V2), it is skipped and summarized as a warning. Field paths
  into nested data are a later change.
- Secure parsing: no DTD processing and no external entity resolution.
- Locators: file, record index and line number.

Out of scope: JSON (V2 change), XSD validation, XSLT or any transformation,
nested field paths (`owner/mail`), mixed-content elements as fields, typed
values derived from `xsi:type` or XSD (all values stay strings, per
`source-adapters` "No type inference from text"), and `.xml` files larger
than available memory if streaming proves insufficient (see design).

## Capabilities

### New Capabilities

- `xml-source`: reading XML files into records of the `source-adapters`
  model, covering record selection, flat field derivation, repeated elements
  as lists, secure parsing, and XML locators.

### Modified Capabilities

None. `source-adapters` already covers new formats through the registry.

## Impact

- Goes beyond req-de.md (FR-01 lists only XLSX/CSV). This is the V3 scope
  decision of 2026-12-09.
- Code: `src/Sources/XmlSource.psm1`, a registry entry, tests and fixtures.
  .NET `System.Xml` only, with no new dependency.
- Import profiles reuse the `recordPath` option from V2, with a
  slash-separated element path.
- Produces list values from repeated elements; the multi-value converters
  already accept lists since JSON (V2).
- Depends on `add-source-adapter-architecture` and `add-json-source-adapter`
  (both archived), so the shared nested-content policy and list handling
  already exist.
- **Safety guarantees: none affected** (read-only). Secure XML parsing adds
  protection against XXE and entity-expansion attacks from untrusted files.
