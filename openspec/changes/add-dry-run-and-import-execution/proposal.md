# Proposal

## Why

The two ways a run ends, simulating (FR-07) and actually creating items
(FR-08), carry the product's main risk. A dry run that accidentally writes,
or an import that reports a half-failed batch as entirely failed, causes
duplicates or lost trust. req-de.md §7 explicitly demands that the items
actually created stay traceable when a batch fails. This needs a precise
contract before the writer is built.

## What Changes

- **Dry run** (FR-07): every stage up to and including validation runs, and
  no request that changes anything in SharePoint is made. Read requests for
  schema, lookups and users are allowed. Output: record counts, the field
  mapping, converted values per record, and all errors and warnings.
- **Import execution** (FR-08): valid records are created with
  `Add-PnPListItem`, in batches of `batchSize` (default 100) using PnP
  batching. A `batchSize` of 1 writes item by item.
- Per-record outcome: `Created` with the new item ID, `Failed` with the
  error, or `Unknown` when the outcome cannot be determined. `Unknown` is
  never counted as created or failed.
- Partial batch failure (§7): the importer determines which items of the
  batch were created. Records it cannot determine become `Unknown`.
- `continueOnError` (default true): when false, the run stops after the
  first failed record or batch, and the remaining valid records stay `Valid`
  (not attempted).
- **Failed records file:** after an executing run with `Failed` or `Unknown`
  records, those records are written to a separate CSV file containing their
  original source values, locator, status and error codes, ready to correct
  and re-import.
- Only new items are created. Existing items are never updated (FR-08 "no
  automatic update").

Out of scope: report layout and file formats (`import-reporting`), value
conversion (`value-conversion`, `field-resolvers`), confirmation and the
safety refusals (`import-safety`), re-running failed records from a
previous report (`import-resume`), attachments and documents (§1.2),
update/upsert (later change), throttling tuning beyond PnP's built-in retry.

## Capabilities

### New Capabilities

- `dry-run`: simulating an import, covering which stages run, the guarantee
  that nothing is changed, and what the simulation outputs.
- `import-execution`: creating list items from valid records, covering
  batching, per-record outcomes and item IDs, partial batch failures,
  `continueOnError`, and the failed-records file.

### Modified Capabilities

None.

## Impact

- Implements req-de.md FR-07 and FR-08 fully, the §7 last paragraph (partial
  batch failure) and §10.5 (dry run). It contributes the outcome data for
  FR-09 (reporting).
- Code: `src/SharePoint/ListWriter.psm1`, the dry-run path in
  `src/Core/ImportEngine.psm1`, `src/Reporting/FailedRecords.psm1`; unit tests
  with mocked `Add-PnPListItem`, `New-PnPBatch` and `Invoke-PnPBatch`;
  integration tests against the dedicated test list.
- Depends on `add-module-skeleton-and-import-command` (stage order,
  `-Execute` gate, result object) and on `record-validation` (which records
  are `Valid`).
- **Safety guarantees:** this change implements the write side of them.
  Insert-only (only `Add-PnPListItem` is used for list items), dry run
  writes nothing, and only `Valid` records are written (validation-first). No
  guarantee is weakened.
