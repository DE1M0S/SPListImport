# Design

## Context

This change builds on `source-adapters` (V1). JSON is the first
hierarchical source, so it establishes the flat-field policy that `xml-source`
(V3) mirrors: nested content is skipped with a warning, multiple values become
lists, and the field set is the union over records.

Probe on 2026-12-09 with pwsh 7.6.9 (scratch script, not committed):

- `'{"d":"2024-03-01T00:00:00Z"}' | ConvertFrom-Json` returns `.d` as a
  `[DateTime]`. That is type inference from text.
- `[System.Text.Json.JsonDocument]::Parse(...)` keeps both members of a
  duplicate key when enumerated, reports `ValueKind`, and `GetRawText()`
  returns numbers with their exact digits (`12.50`).

## Goals / Non-Goals

**Goals:**

- Exact values with no hidden conversion.
- The same user-visible behavior as XML for nested content and lists.

**Non-Goals:**

- Streaming files larger than memory (see Risks).
- NDJSON and REST sources (later changes).

## Decisions

### D1: `System.Text.Json.JsonDocument`, not `ConvertFrom-Json`

`ConvertFrom-Json` converts date-like strings (the probe above). The
`-DateKind String` switch exists only in PowerShell 7.5+, but the code
targets 7.4. It also collapses duplicate keys silently and turns numbers into
`Int64`/`Double`, so `12.50` becomes `12.5` and large values lose precision.
`JsonDocument` has none of these problems. Numbers go through
`[decimal]::Parse(GetRawText(), Invariant)`, so precision is exact and an
overflow is detectable. Rejected: `Utf8JsonReader` for streaming. It is a
`ref struct` and cannot be used from PowerShell code.

`JsonDocumentOptions`: `AllowTrailingCommas = $false`,
`CommentHandling = Disallow` (strict JSON), `MaxDepth` left at the default (64).

### D2: Duplicate keys detected per object

`EnumerateObject()` yields duplicates, so each record keeps a
case-sensitive set of seen names. A repeat becomes a read issue (the spec),
and the first value is kept only for display. The record is invalid anyway.
Case-insensitive collisions (`Title` / `title`) are caught by the
architecture's duplicate-field-name rule at the field-set level.

### D3: Record path = dot-separated property names

XML (V3) will use the same key with a slash-separated element path. There are no
wildcards, filters or array indexes. Property names that contain dots cannot
be addressed. This is an accepted limitation until a full path syntax is
designed together with nested field paths.

### D4: Locators as JSON paths

JSON parsers do not expose line numbers through `JsonDocument`, and minified
files are single-line anyway. `$.export.projects[4]` is unambiguous and
can be used directly with tools like `jq`.

### D5: Field union via the parsed document

The document is in memory (D1), so `Get-JsonSourceInfo` iterates the record
array once for the field union and the nested-content warnings, with no
second file read (XML in V3 needs two streaming passes instead).

### D6: Details settled during implementation (2026-12-11)

- **File:** `src/Sources/JsonSource.ps1`, dot-sourced like the other
  adapters (the proposal's `JsonSource.psm1` predates that convention).
- **Encoding:** `JsonDocument` accepts invalid UTF-8 inside strings and fails
  only when the value is read. The adapter checks the whole file with a
  strict UTF-8 decoder first and stops with `SourceEncodingInvalid`, like
  CSV. A UTF-8 byte-order mark is allowed. `-Encoding` does not apply.
- **Errors:** invalid JSON is `SourceUnreadable` with a 1-based line and
  position; a non-array root without a path is `RecordPathRequired`; a
  malformed path or one that does not reach an array is `RecordPathInvalid`,
  naming where it stopped. Path segments compare case-sensitively.
- **Two parses:** `Get-JsonSourceInfo` and `Read-JsonSource` each parse the
  file (as XLSX opens it twice). Each walks the record array once for the
  union and the nested counts (D5).
- **Nested-content summary:** the source info carries
  `Details.skippedNested` (`{ Name; Records }`). The read stage adds it to
  the read statistics as `SkippedNested`, warns once per property
  (`source-nested-skipped`), and the report gets the optional
  `source.skippedNested` and a note. Any later hierarchical adapter (XML)
  uses the same hook.
- **Mixed property:** a property that is a value in some records and nested
  in others is a field; each record where it is nested gets the read issue
  `read-value-nested`, so no value is dropped silently.
- **Further read issues:** `read-record-not-object`,
  `read-duplicate-property` (D2; trimmed names, case-sensitive within a
  record), `read-property-name-empty`, `read-number-out-of-range` (also for a
  list item).
- **Locator parts:** `{ path = '$.export.projects[4]'; index = 4 }`;
  `Display` is `<file>, <path>`. Resume keys on the parts.
- **Values:** numbers go through `[decimal]::Parse(raw, Float, Invariant)`, so
  `1.5e2` is 150 and `12.50` keeps its scale. Strings pass the shared
  normalization (empty and whitespace-only become null).

## Risks / Trade-offs

- [`JsonDocument` holds the whole file in memory (pooled buffers)] → this is
  fine for exports up to a few hundred MB. Larger files fail with an
  out-of-memory error. Mitigation: document the limit and revisit with
  NDJSON support.
- [`JsonDocument` must be disposed] → `try/finally` in the adapter; covered
  by a test that reads the same file twice in one session.
- [Many APIs wrap values in nested objects (`{"owner":{"mail":…}}`)] → as in
  XML, they are skipped with a warning until nested field paths exist.

## Migration Plan

None. This is a new adapter.
