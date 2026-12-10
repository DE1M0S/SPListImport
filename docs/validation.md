# Record validation

Validation decides, **before anything is written**, which records can be
imported. It runs after [value conversion](conversion.md) and the
[resolvers](resolvers.md), the same way in a dry run and in a real import,
so a dry run predicts exactly which records a real import would write.
Normative behavior: the `record-validation` spec
(`openspec/changes/add-record-validation/specs/` until the change is
archived, then `openspec/specs/record-validation/`).

Validation only **reads** the target list (for unique values and duplicate
detection); it never changes it.

## Order

```text
1. import-level checks                       stop the run on an error
2. per record: required values, text length, number range
3. across records: unique values (source and list), duplicate detection
4. status: Empty stays Empty; any error -> Invalid; otherwise Valid
```

Validation never stops at the first problem: every record gets its complete
list of issues, together with its read, conversion and resolution issues. A
record is **Invalid** if it has at least one error, and **Valid** otherwise.
Warnings never make a record invalid. Empty records (all cells empty) keep
the status **Empty** and are skipped.

## Import-level checks

These would give every record the same error, so they stop the run instead
(run errors with a stable ID):

| Error ID | When |
|---|---|
| `SPListImport.MappedFieldNotWritable` | a source column is mapped to a read-only, computed or calculated field (column mapping normally stops such a run already, with `SPListImport.MappingInvalid`) |
| `SPListImport.RequiredFieldUnmapped` | a **real import** where a required field without a default value has no source column (column mapping normally stops it already, with `SPListImport.MappingIncomplete`) |
| `SPListImport.DuplicateCheckFieldInvalid` | `options.duplicateCheckFields` names a field that is not a mapped target field |

A **dry run** with an unmapped required field (and no default value) does
not stop: every non-empty record gets `required-value-missing` for that
field, so the dry run shows that a real import could write none of them.

## Record checks

| Check | Issue |
|---|---|
| A mapped required field has no value. Not raised if the field has a default value (SharePoint applies it), or if the value failed to convert (that issue is reported instead). | `required-value-missing` |
| A Text value is longer than the field's maximum length (255 if the field states none). The message states both lengths: "has 60 characters; the maximum is 50". | `text-too-long` |
| A Choice or MultiChoice fill-in value is longer than 255 characters. | `text-too-long` |
| A Number, Integer or Currency value is below the field's minimum or above its maximum. The message states the range: "allowed is from 0 to 100", "at least 0", "at most 5". | `number-out-of-range` |

## Unique values

For fields that enforce unique values, validation compares **converted**
values, as SharePoint does: text ignoring case and surrounding spaces
(`in progress` equals `In Progress `), numbers by value, date-times as UTC
instants, lookups and people by ID.

- **Within the source:** if several records have the same value, **all** of
  them get `unique-duplicate-in-source`, each naming the other records
  ("also occurs in: tasks.csv, row 9"). Validation does not pick a winner:
  you decide which record is right.
- **Against the list:** a value that an existing item already has gives
  `unique-exists-in-list`, naming the item ID. The list is queried for the
  distinct values only, 500 per query.

Validation cannot see changes made to the list after it ran; such a
conflict fails the item at write time.

## Duplicate detection (opt-in)

Re-importing the same file would create every item again. To notice this,
name the fields that identify an item:

```json
"options": {
  "duplicateCheckFields": ["Title", "DueDate"]
}
```

(Parameter: `-DuplicateCheckFields Title, DueDate`.) A record whose values
for **all** these fields equal those of an existing list item or of another
record gets the **warning** `possible-duplicate`, and the validation summary
counts them ("2 possible duplicate(s)."). The record stays valid: V1 only
warns, it never skips or updates. Without the option, there is no duplicate
check and no extra query.

The list is queried on the **first** listed field, so list an indexed field
first. If that field is not indexed and the list has more than 5,000 items,
or if it holds several values, the check against the list is skipped with a
warning (the check within the source still runs).

## Issue codes

| Code | Severity | Raised by |
|---|---|---|
| `required-value-missing` | Error | required field without value or without mapped column (dry run) |
| `text-too-long` | Error | Text, Choice/MultiChoice fill-in |
| `number-out-of-range` | Error | Number, Integer, Currency |
| `unique-duplicate-in-source` | Error | fields with unique values |
| `unique-exists-in-list` | Error | fields with unique values |
| `possible-duplicate` | Warning | `duplicateCheckFields` |

Conversion and resolver issue codes: [conversion.md](conversion.md#issue-codes),
[resolvers.md](resolvers.md#issue-codes).
