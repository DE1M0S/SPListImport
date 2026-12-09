# Tasks

Prerequisites: `add-module-skeleton-and-import-command` (engine, `-Execute`
gate, PnP mocks) is implemented.

## 1. Spike

- [ ] 1.1 Against the dedicated test list (integration environment), run a 3-request batch with one request that fails on purpose (value too long for a Text field), using `Invoke-PnPBatch -Details`. Record in `docs/SESSION_LOG.md` what is returned per request (success flag, item ID, error). The offline part of this spike is already in design.md (Context); the open point is whether `ResponseJson` contains the new item's `Id`. Verify by attaching the captured output, with tenant URLs redacted

## 2. Dry run

- [ ] 2.1 Implement the dry-run path: all stages up to validation, writer skipped, `Valid` status (design D1). Verify with a Pester test in which every PnP write cmdlet is mocked to throw, and a dry run over a fixture with person, lookup and choice fields completes
- [ ] 2.2 Implement the dry-run output (counts, mapping, converted values per record, issues with locators) handed to reporting. Verify with a Pester test for the `1.234,50` / `de-DE` example
- [ ] 2.3 Add a Pester test that runs the same fixture as a dry run and as a mocked executing run. Verify that the set of `Invalid` records and their issue codes are identical

## 3. Writer

- [ ] 3.1 Implement `ListWriter.psm1`: valid records only, `Add-PnPListItem` only, batches by `batchSize`, `batchSize` 1 without `-Batch` (D2). Verify with Pester tests: 250 records give batches of 100/100/50, invalid records are never passed, and no `Set-`/`Remove-PnPListItem` is ever called
- [ ] 3.2 Implement `batchSize` range validation (1-1000) before connecting. Verify with Pester tests for 0, 1, 1000 and 1001
- [ ] 3.3 Implement per-record outcome mapping from batch details, including the partial-failure and connection-loss rules (D3), based on the spike result. Verify with Pester tests that mock a batch with one failed request and a batch that throws mid-way
- [ ] 3.4 Implement `continueOnError` (D5) and "Unknown is never retried". Verify with Pester tests for the stop-on-first-failure example (30 records stay `Valid`) and for the `Unknown` summary text

## 4. Failed records file

- [ ] 4.1 Implement the failed-records CSV (D4: columns, original values, lists joined with `multiValueDelimiter`, UTF-8 BOM) and its path in the result object. Verify with Pester tests for 2 failed records, for none, and that the file re-reads through the CSV source adapter with the same values

## 5. Integration

- [ ] 5.1 Add an integration test (`tests/Integration`) that imports a fixture into the test list. Verify that created item IDs exist with the expected values and that all items present before the run are unchanged (compare snapshots of ID, Modified and field values)
- [ ] 5.2 Document dry run, execution, batch size trade-offs and `Unknown` handling in `docs/usage/import-execution.md`. Verify the examples match the tested behavior
- [ ] 5.3 Run `pwsh ./build/Invoke-Checks.ps1` and verify it passes; then update `TODO.md`
