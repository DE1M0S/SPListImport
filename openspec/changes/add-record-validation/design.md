# Design

## Context

Validation is the gate between conversion/resolution and writing. Its inputs
are records with read issues (`source-adapters`), the mapping
(`column-mapping`), field schemas (`schema-discovery`), converter and
resolver results (`add-value-converters`, `add-field-resolvers`), and
read access to the target list. Its output is, per record, the status
(`Empty`/`Valid`/`Invalid`), the issues and the converted values. Those go to
`dry-run` and `import-execution`. The motivation is in proposal.md.

## Goals / Non-Goals

**Goals:**

- One function that answers "can this record be written?", used by both the
  dry run and the real import, so the two cannot drift.
- Catch constraint violations that SharePoint would otherwise reject at write
  time (unique values), because a rejected item inside a batch makes outcomes
  harder to trace (req-de.md §7).

**Non-Goals:**

- Guaranteeing that every valid record will be written. List validation
  formulas, permissions and concurrent changes can still fail an item at
  write time (`import-execution` reports `Failed`).

## Decisions

### D1: Pipeline order

```text
import-level checks (writable fields, required fields mapped)  -- stop on error
  v
per record: read issues -> convert/resolve each mapped field -> record checks
  v
cross-record checks: unique within source, unique against list, duplicates
  v
status per record (Error present -> Invalid)
```

Import-level problems stop early because they would otherwise produce the
same error on every record. Cross-record checks need all converted values,
so they run after the per-record pass. The engine holds the converted records
in memory (see `add-source-adapter-architecture` Risks: buffering for
validation-first).

### D2: Compare converted values, not source text

Unique and duplicate checks compare the *converted* values (canonical choice,
UTC date-time, resolved IDs, trimmed text, case-insensitively for text as
SharePoint does). `in progress` and `In Progress` are the same value after
conversion, and SharePoint would see them as duplicates too.

### D3: List queries for unique and duplicate checks

For each unique field, the distinct converted values are queried with CAML
`<In>` in batches of up to 500 values (`Get-PnPListItem -Query`), with
`ViewFields` limited to `ID` and the field. SharePoint requires unique fields
to be indexed, so these queries stay below the list view threshold. For
`duplicateCheckFields`, the first listed field is queried the same way and
the rest of the comparison happens in memory. If that field is not indexed and
the list is over 5,000 items, the check is skipped with an import-level
warning instead of failing on throttling.

Rejected: relying on SharePoint to reject duplicates at write time. A
rejected item inside a batch makes outcomes harder to trace, and the user
would learn about it only after a partial import.

### D4: All duplicates in the source are invalid

When two records share a unique value, both are marked invalid. Rejected:
"first one wins", which silently picks one of two conflicting records. The
user must decide which one is right.

### D5: Duplicate detection is a warning, opt-in

req-de.md §10.6 says that a re-import must not create duplicates *unnoticed*,
and makes duplicate detection optional in V1. A warning makes duplicates
noticed (dry run counts, report) without blocking legitimate repeated items.
Without `duplicateCheckFields` there is no sensible key, so there is no check.

### D6: Required with default value

SharePoint applies a field's default value when the field is missing from the
written item. Because null values are left out of the write (converters D2),
a required field with a default is satisfied. Validation therefore checks
`Required` together with `DefaultValue`.

## Risks / Trade-offs

- [The list changes between validation and writing (another user adds the
  same unique value)] → the write fails for that item and is reported as
  `Failed`. This is not preventable without locking, which SharePoint does
  not offer.
- [Memory for very large imports, because all converted records are held for
  the cross-record checks] → fine for V1 file sizes, and revisited with
  streaming sources.
- [Text uniqueness in SharePoint is case-insensitive, and the comparison of
  other types (dates with time, lookups) must match SharePoint's own] →
  covered by integration tests against a list with unique fields.

## Migration Plan

None. This is greenfield code.

## Implementation notes (2026-12-10)

- **File:** `src/Core/ValidationStage.ps1` (replacing the stub), not
  `ValidationEngine.psm1`: the module dot-sources internal `.ps1` files, and
  the stage functions live in one module.
- **Conversion is not repeated (D1):** conversion and resolution run in the
  conversion stage just before validation; validation reads `Record.Values`
  and the issues already on the record. Records with `Status = Empty` are
  skipped.
- **Overlap with column-mapping:** the archived `column-mapping` spec stops
  a run with a non-writable target in every run (`MappingInvalid`) and a
  real import with an unmapped required field (`MappingIncomplete`), while a
  dry run continues. Validation keeps both checks as safety nets
  (`MappedFieldNotWritable`, `RequiredFieldUnmapped`). The requirement
  "Required fields must be mapped" was reworded before implementation: a
  dry run does not stop, but every non-empty record gets
  `required-value-missing` for the unmapped field, so the dry run shows the
  records as invalid instead of valid.
- **Required values:** not raised for a field whose value failed to convert
  (that conversion error is already on the record).
- **Text length:** a Text field without `MaxLength` uses 255. Choice
  fill-in: items not among the field's choices, 255 characters.
- **Comparison keys (D2):** `ConvertTo-ImportComparisonKey` handles both
  converted values and list item values: trimmed lower-case text, invariant
  numbers, UTC date-times (`[datetime]` from CSOM and the converters' UTC
  strings), `LookupId` for lookup and user values, sorted lists. Pending
  users (not yet in the site) are compared by login name and not queried.
- **List queries (D3):** `Get-ImportListItemMatch`, CAML `<In>` with 500
  values per query, `ViewFields` ID + the field (+ the other duplicate
  fields); lookups and users with `LookupId='TRUE'`, date-times with
  `IncludeTimeValue` and `StorageTZ`. The schema's list object now carries
  `ItemCount` for the threshold check.
- **Duplicate detection (D5):** also skipped against the list (with a
  warning) when the first field holds several values. A field of
  `duplicateCheckFields` that is not mapped stops the run
  (`DuplicateCheckFieldInvalid`). The validation summary line counts the
  possible duplicates when the option is set.
- `duplicateCheckFields` already exists in the profile schema and the
  options (import-profiles); nothing to add there.
- **Integration test** (task 4.4) is written in
  `tests/Integration/RecordValidation.Tests.ps1` (new test field `ItCode`)
  but has not run: it needs the test tenant.
