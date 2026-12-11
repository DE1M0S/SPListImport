# Design

## Context

This change builds on the `source-adapters` contract, which includes list
values in the neutral model (architecture change D1) and the adapter
functions `Get-…SourceInfo` / `Read-…Source` (D3). XML follows the
flat-field policy that JSON (V2, `add-json-source-adapter`) established. The motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- Typical "list of records" XML exports import without configuration, or
  with only a record path.
- The same flat-field policy as JSON (V2), so both
  hierarchical formats behave the same way.
- Safe handling of untrusted files.

**Non-Goals:**

- Nested field paths. They will be designed once for XML and JSON together
  in a later change, which will also decide the mapping/profile syntax for
  paths.
- Full XPath.

## Decisions

### D1: Streaming `XmlReader` with secure settings

`XmlReaderSettings`: `DtdProcessing = Prohibit`, `XmlResolver = $null`,
`IgnoreComments`, `IgnoreProcessingInstructions`. Each record element is
read with `ReadSubtree()` into an `XElement`, which keeps memory per record
and gives line numbers through `IXmlLineInfo`. Rejected: `[xml]` /
`XmlDocument.Load`. It loads the whole file into memory, has no line info per
node unless you are careful, and its secure defaults depend on how it is
configured.

### D2: Two passes for the field union

`Get-XmlSourceInfo` streams once to collect field names (union, in order
of first occurrence) and the nested-content warnings. `Read-XmlSource`
streams again to emit records. This costs a second read but keeps memory
flat, and mapping needs the full field list before conversion.

### D3: Local names only, `@` prefix for attributes

Namespaces are ignored for naming. If two child elements with the same local
name but different namespaces occur in one record, they are treated as a
duplicate field name, and the architecture change's duplicate check applies
(read fails). `@` cannot occur in XML element names, so `@id` (attribute)
and `id` (element) never collide. It mirrors XPath, which XML users know.

### D4: Repeated elements → list; single element → scalar

A field is a list only in the records where it actually repeats. The
multi-value converters accept a scalar as a one-item list, so a field that
is sometimes single and sometimes repeated still converts correctly.
Rejected: deciding list vs. scalar from the schema of the target field. That
would make the adapter target-aware, which `source-adapters` forbids.

### D5: Record-path syntax is a simple element-name path

`export/projects/project` is matched against local names from the root.
There are no predicates, wildcards or axes. Users who need more can
preprocess the file, and full XPath can be added later as a new option
without changing this one.

### D6: Details settled during implementation (2026-12-11)

- **File:** `src/Sources/XmlSource.ps1`, dot-sourced like the other
  adapters (the proposal's `XmlSource.psm1` predates that convention).
- **Record path:** the first segment must be the root element's local name
  (`export/projects/project`); each segment must be an XML NCName. A root
  mismatch or no match is `RecordPathInvalid` naming the path. One segment
  selects the root element itself as the only record. Subtrees off the path
  are skipped with `XmlReader.Skip()`.
- **DTDs:** `DtdProcessing = Prohibit` raises a plain `XmlException`; the
  adapter recognizes it by its message (the runtime ships English messages
  only) and reports `DtdNotSupported`. Other `XmlException`s are
  `SourceUnreadable` with line and position.
- **Passes:** `Get-XmlSourceInfo` streams once; `Read-XmlSource` streams
  twice (union first, then records), so a run reads the file three times,
  one record in memory at a time.
- **Nested-content summary:** the same `Details.skippedNested` hook as JSON.
  The shared warning and report note are now format-neutral
  (`source-nested-skipped: 'owner' was skipped in N record(s) ...`); the
  JSON docs and test follow.
- **Mixed element:** text-only in some records and with child elements in
  others is a field, with `read-value-nested` on the records where it is
  nested (as JSON). Mixed content (text and elements) is nested.
- **Ignored:** namespace declarations, attributes in the XSI namespace
  (`xsi:nil` is honored as null, `xsi:type` ignored), attributes of child
  elements, the record element's own text, comments and processing
  instructions.
- **Duplicates:** two attributes or two child elements of one record with
  the same local name in different namespaces stop the read with
  `DuplicateFieldName` (D3), naming the record.
- **Locator parts:** `{ record = <1-based index>; line = <start tag line> }`;
  `Display` is `<file>, record N, line L`.

## Risks / Trade-offs

- [Real exports often wrap single values in nested elements
  (`<owner><mail>…`)] → as in JSON, those are skipped with a warning, so the user
  sees what was dropped. Nested paths are the most likely next change.
- [Whitespace in text content (pretty-printed XML)] → the architecture's
  trimming (empty/whitespace → null, trim names) applies. Inner whitespace of
  values is kept.
- [Mixed content (`<note>Text <b>bold</b></note>`)] → it has child elements,
  so it counts as nested and is skipped with a warning.
- [Huge single-line XML files] → line numbers are all 1, and the record index
  still identifies the record.

## Migration Plan

None. This is a new adapter, and existing imports are unaffected.
