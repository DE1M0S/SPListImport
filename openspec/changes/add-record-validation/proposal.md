# Proposal

## Why

req-de.md makes validation the gate in front of every write: "no write
operation before the record has been validated successfully" (§10.4), and
"errors should be detected before the import starts, wherever possible"
(FR-06). Converters and resolvers find value-level problems. But required
fields, field lengths, number ranges, writability, unique-value constraints
and possible re-import duplicates span the whole record or the whole source,
and need one place that decides whether a record is valid.

## What Changes

- **Validate everything first:** all candidate records are converted,
  resolved and checked before the first item is written, with identical
  validation in dry runs and real imports.
- **All issues per record:** validation does not stop at the first problem.
  Each record gets its complete list of issues and the status `Valid` or
  `Invalid` (shared outcome statuses).
- **Import-level checks** before record checks: mapped target fields must be
  writable, and required fields without a default value must be mapped.
- **Record checks:** required values, Text and Choice fill-in maximum length,
  Number minimum and maximum, plus all converter and resolver issues, plus
  read issues from the source.
- **Unique-value fields** (`EnforceUniqueValues`): duplicates within the
  source and values that already exist in the list are errors, found during
  validation, not at write time.
- **Duplicate awareness** (§10.6): opt-in check, configured with
  `duplicateCheckFields`, that warns about records that match an existing
  item or another record on those fields.
- Warnings never make a record invalid.

Out of scope: the conversion and resolution rules themselves
(`add-value-converters`, `add-field-resolvers`); what happens to valid
records when others are invalid (`continueOnError`, owned by
`import-execution`); the report format (`import-reporting`); dry-run output
(`dry-run`); custom validation formulas of lists and columns (SharePoint
evaluates them at write time, and failures are reported as `Failed` by
`import-execution`); update or skip handling for duplicates (V1 only warns).

## Capabilities

### New Capabilities

- `record-validation`: decides before any write whether each record can be
  imported. It covers import-level field checks, required values, lengths and
  ranges, unique-value constraints, opt-in duplicate detection, and complete
  per-record issue lists.

### Modified Capabilities

None.

## Impact

- Implements req-de.md FR-06 (required fields, data types, choice values,
  user existence, lookups, taxonomy terms, date formats, empty values, maximum
  field lengths, field writability; errors before the import starts), §10.4
  (validation first), §10.6 (idempotency awareness, optional duplicate
  detection in V1), and §9 test case "missing required fields".
- Code: `src/Core/ValidationEngine.psm1`, `tests/Unit/Core/`. It reads the
  list (read-only CAML queries) for unique-value and duplicate checks.
- Depends on: `add-source-adapter-architecture` (records, read issues,
  `Empty` records), `add-value-converters`, `add-field-resolvers`,
  `schema-discovery` (`Required`, `DefaultValue`, `ReadOnlyField`,
  `MaxLength`, `MinimumValue`/`MaximumValue`, `EnforceUniqueValues`,
  `Indexed`), and `column-mapping` (target fields).
- Profile option `duplicateCheckFields` (list of target field internal names;
  default: none) is introduced here and must be added to `import-profiles`.
- **Safety guarantees: strengthened.** This change implements validation-first.
  It reads the target list but never writes.
