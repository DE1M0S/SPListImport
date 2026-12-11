# Design

## Context

Both hierarchical adapters already separate a record into flat values and
"nested" names, see the archived changes `add-json-source-adapter` (D6) and
`add-xml-source-adapter` (D6):

- `src/Sources/JsonSource.ps1`: `Get-JsonRecordProperty` sorts each top-level
  property into values or nested names; `Test-JsonNested` treats objects and
  arrays of objects or arrays alike.
- `src/Sources/XmlSource.ps1`: `Get-XmlRecordContent` groups the child
  elements by local name; any group with child elements is nested. Attributes
  of child elements are ignored.
- Both feed the same hook: source info `Details.skippedNested`
  (`{ Name; Records }`) → read statistics → `source-nested-skipped` warning
  and report `source.skippedNested`. Both raise `read-value-nested` when a
  name is a field in one record and nested in another.

Mapping, conversion, profiles and reports use source field names as opaque
strings. `ConvertTo-ImportNormalizedName` drops everything but letters and
digits, so `owner.mail` already normalizes to `ownermail`. Nothing after the
adapters needs to change.

## Goals / Non-Goals

**Goals:**

- One flattening rule and one path syntax, implemented once per adapter
  with identical observable results for equivalent JSON and XML.
- No change to the record model, the engine, the mapping or the report
  schema.

**Non-Goals:**

- Paths into arrays of objects (indexes, wildcards, projections).
- A switch to restore the old skipping behavior (see Risks).

## Decisions

### D1: Flatten automatically, not on request (user decision, 2026-12-11)

Every nested value outside arrays of objects becomes a path field.
Rejected: opt-in extraction of only the paths named in the mapping. It keeps
the field list short, but automatic matching (the importer's main feature)
would never see nested values, the adapter would have to know the mapping
(the source-adapters contract forbids target knowledge), and
`Get-…SourceInfo` would depend on options it does not have today.

### D2: Dots for both formats (user decision, 2026-12-11)

`owner.mail` in JSON and XML; attributes as `owner.@id`. A user mapping the
same data from either format writes the same mapping and the same profile.
Rejected: `owner/mail` for XML, which would match XML's record-path syntax
but give one profile two dialects. The record path keeps its released
per-format syntax; it addresses the record set, not a field, and is rarely
written by hand more than once.

### D3: Recursive walk per adapter, emitting (path, value) pairs

Each adapter gets one recursive function that walks a record and returns,
in document order:

- `Values`: ordered path → raw value (scalar, `object[]` list, or `$null`);
- `Skipped`: paths whose content is not imported (arrays of objects/arrays;
  repeated elements with children; mixed content);
- `Duplicates`: JSON duplicate keys, now also at nested levels (the read
  issue names the full path).

JSON: object → recurse with `prefix.name`; array of scalars → list; array
containing an object or array → skipped; scalar/null → value; `{}` → nothing.
XML: element attributes first (`path.@name`, XSI and namespace declarations
excluded), then child elements grouped by local name: text-only group → value
or list (its attributes → lists for repeated elements, D6); single element
with children → recurse; repeated with children, or mixed content →
skipped. The record element itself is the root of the walk with prefix `''`,
so top-level fields keep their current names (`title`, `@id`).

The JSON top-level code path and the nested code path become the same
function, so existing behavior for flat files is unchanged by construction.

### D4: Collision check by origin, not only by name

A literal key `"owner.mail"` and the path `owner` → `mail` produce the same
name, and the union (a set) would silently merge them. The summary pass
therefore records, per name, whether it came from a literal name or a path
(for XML: whether it contains a `.` as part of an element name, which NCName
allows). A name seen with both origins stops the read with
`DuplicateFieldName` naming both. Case-insensitive collisions between
different names keep going through `Assert-UniqueSourceFieldName`.

### D5: `read-value-nested` generalized to "skipped where others deliver"

A record gets `read-value-nested` for skipped path `P` when the source's
field set contains `P` or any name starting with `P.`. This covers the old
case (scalar in one record, array of objects in another) and the new ones
(one `<phase>` in one record, two in another). An object in one record and a
scalar in another no longer raises it: both shapes are imported (`owner`,
`owner.mail`). The check is a shared helper in `src/Sources/SourceRecord.ps1`
so both adapters agree.

### D6: Attributes of repeated text-only elements become lists

`<tag id="1">Red</tag><tag id="2">Blue</tag>` gives `tag` = `Red, Blue` and
`tag.@id` = `1, 2`. Lists omit missing and empty values, like element lists,
so the two lists are not positionally aligned when values are missing. This
is documented; aligning them would need null list items, which the neutral
model forbids.

### D7: Skipped-content summary keeps its shape

`Details.skippedNested` entries keep `{ Name; Records }`, with `Name` now a
path (`history`, `owner.roles`). The warning text, report section and schema
stay as they are.

## Risks / Trade-offs

- [Wide nested objects produce many new source fields, each with an
  `unmapped-source-field` warning] → the warnings do not block an import;
  the docs show how to ignore fields with `$null` in the mapping. If real
  files show this to be noisy, a later change can summarize unmapped
  warnings.
- [Behavior change: a nested value can now match a list field automatically
  and be written where it was skipped before] → it is visible in the dry-run
  mapping table, which every real import is preceded by (dry run is the
  default); the README and source docs call out the change.
- [Literal keys with dots collide with paths] → rare in practice; the read
  stops with a clear error rather than mixing values (D4).
- [Deep or very wide records cost more PowerShell recursion per record] →
  JSON depth is capped by `JsonDocument` (64); measure with
  `build/Measure-Import.ps1` on a nested fixture and record the result.

## Migration Plan

None for users: no option, profile key or report field changes. Imports of
flat files are unchanged. Imports of nested files deliver additional fields;
the change is announced in the README and the source docs. Rollback is a
revert of the adapter changes.
