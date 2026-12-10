# Design

## Context

**Offline spike, 2026-12-09** (PnP.PowerShell 3.5.0 metadata plus a reading
of the pnp/powershell `dev` and pnp/pnpcore sources; no tenant was used):

- `Invoke-PnPBatch` parameters: `-Batch`, `-Details`, `-StopOnException`,
  `-Force`. Output types: `BatchResult` (`ErrorMessage`, `ResponseCode`,
  `Request`) for failed requests, and with `-Details` additionally one
  `Model.BatchRequest` (`HttpStatusCode`, `ResponseJson`) per queued request.
  Errors are written as **output objects**, not thrown and not written to the
  error stream. The error list comes first, then the details.
- Order: verified. PnP Core numbers requests in queue order (`SortedList`
  keyed by an incrementing `Order`), so the n-th detail object belongs to the
  n-th `Add-PnPListItem` call.
- By default (no `-StopOnException`) the batch continues after a failed
  request and the errors are collected. With `-StopOnException` the remaining
  requests are skipped. (Taken from a source summary; not verified verbatim.)
- PnP Core splits SharePoint REST batches at 100 requests
  (`MaxRequestsInSharePointRestBatch = 100`), so a `batchSize` above 100 is
  sent as several HTTP `$batch` calls. A failure of one HTTP call can
  therefore affect only part of a logical batch, which supports the
  `Unknown` status design.
- Batched `Add-PnPListItem` calls PnP Core `ListItemCollection.AddBatch`.
  **Not verified:** whether its REST response (`ResponseJson`) contains the
  new item's `Id`. Task 1.1 (against a test tenant) must settle this.

The cmdlet, stage order and `-Execute` gate come from
`add-module-skeleton-and-import-command`. Statuses and issues are shared
across changes (`Empty`, `Invalid`, `Valid`, `Created`, `Failed`, `Unknown`).
PnP.PowerShell 3.5.0 is pinned. A probe on 2026-12-09 showed:
`Add-PnPListItem` has `-List`, `-Values`, `-ContentType`, `-Folder`,
`-Label` and `-Batch`; `New-PnPBatch` has `-RetainRequests`;
`Invoke-PnPBatch` has `-Details` and `-StopOnException`. What exactly
`-Details` returns per request, in particular whether created item IDs are
included, was not verified (see Open Questions and task 1.1).

## Goals / Non-Goals

**Goals:**

- A write path that only ever calls `Add-PnPListItem` for list items.
- Exact per-record outcomes, with `Unknown` instead of guessing.

**Non-Goals:**

- Custom throttling or retry logic (PnP retries 429/503 internally).
- Parallel batches.

## Decisions

### D1: Dry run = engine without the writer, plus a read-only guard

The engine skips the write stage in a dry run. Because resolvers (users,
lookups, terms) run before the write stage, `field-resolvers` must use
read-only lookups in a dry run. For example, it must not call
`EnsureUser`/`New-PnPUser`. As a defense in depth, unit tests run dry runs
with *all* known PnP write cmdlets mocked to throw (`Add-PnPListItem`,
`Set-PnPListItem`, `Remove-PnPListItem`, `New-PnPUser`, `Add-PnPField`,
`Set-PnPField`, `Invoke-PnPBatch`, `Invoke-PnPSPRestMethod` with non-GET).
Rejected: relying on the engine skip alone, because resolvers could still write.

### D2: Batching via `New-PnPBatch` / `Add-PnPListItem -Batch` / `Invoke-PnPBatch -Details`

One PnP batch per `batchSize` chunk. `batchSize` 1 calls
`Add-PnPListItem` without `-Batch`, which returns the item directly. That
gives exact outcomes at the cost of speed, and it is the fallback if batch
details turn out to be insufficient. Upper limit 1000: larger chunks hold
many requests in memory, and PnP splits batches into server-side changesets
anyway. The limit only bounds the reporting granularity.

### D3: Determining the outcome after a failed batch

1. If `Invoke-PnPBatch -Details` reports per-request success with item IDs,
   use them directly.
2. Otherwise, or after a connection error, the batch is "ambiguous": records
   that the details report as failed are `Failed`, and the rest are `Unknown`.

Rejected: matching list contents after the fact (querying items created by
the current user since the batch started, comparing field values). There is
no reliable unique key in V1, so a match against a pre-existing look-alike
item could wrongly mark a record as `Created`, and a later re-import would
then skip data. `Unknown` plus explicit user verification is safer. A
deterministic verification needs a key field, which belongs to the
duplicate-detection work in `record-validation`/`import-resume`.

### D4: Failed-records file is CSV, UTF-8 with BOM

Columns: `Locator`, `Status`, `IssueCodes`, `IssueMessages`, then one column
per source field in source order, with the original values. The values are
the ones the source adapter read, not the converted ones, so the user can fix
and re-import. CSV works for every source format: XLSX users open it in
Excel, and the BOM makes Excel detect UTF-8. Rejected: writing back in the
source format (XLSX/XML/JSON writers for each format, and XML/JSON could not
reproduce the skipped nested content). Lists are written joined with
`multiValueDelimiter`. The file lives next to the run report
(`import-reporting` decides the naming). It contains user data by design, so
it is git-ignored and never logged.

### D5: `continueOnError = false` stops at batch granularity

Within a PnP batch, requests are already sent together, so stopping happens
after the batch that contained the failure. With `batchSize` 1 this is
per record.

## Risks / Trade-offs

- [If `-Details` gives no item IDs, every partially failed batch becomes
  mostly `Unknown`] → spike first (task 1.1). If confirmed, recommend
  `batchSize` 1 for imports where traceability matters more than speed, and
  document it.
- [Throttling (429) on large imports] → PnP's built-in retry. The report
  shows elapsed time per batch so throttling becomes visible.
- [The failed-records file contains personal data] → it is written only
  locally, next to the report, and is excluded from logs.

## Migration Plan

None. This is greenfield code.

## Open Questions

- What `Invoke-PnPBatch -Details` returns in PnP.PowerShell 3.5.0 for
  successful and failed `Add-PnPListItem` requests. This is answered by spike
  task 1.1 against the test list. The specified behavior does not change
  either way (D3 falls back to `Unknown`), only how often `Unknown` occurs.

## Implementation notes (2026-12-10)

- **Files:** `src/SharePoint/WriteStage.ps1` (replacing the stub), not
  `ListWriter.psm1`: the module dot-sources internal `.ps1` files.
  The failed-records file is `src/Reporting/FailedRecords.ps1`, and the run
  output (counts, mapping, values, issues) is `src/Reporting/RunOutput.ps1`.
  User docs are in `docs/import-execution.md`, next to the other user docs,
  not `docs/usage/`.
- **Engine order:** validation, then (only with `-Execute` and
  `ShouldProcess`) `Complete-ImportUserResolution` (adds the users reported
  as `user-will-be-added`), the writer and the failed-records file. The run
  output goes to `Context.Output` for reporting; a dry run also prints its
  summary and issues.
- **D1, read-only guard:** the dry-run tests mock every PnP write cmdlet to
  throw. `Invoke-PnPSPRestMethod` is allowed only for the people-picker POST
  (`clientPeoplePickerResolveUser`), which resolves a user without changing
  the site; field-resolvers uses it in a dry run.
- **D3, outcome mapping (offline, pending task 1.1):** with `-Details`, the
  `BatchRequest` objects are matched to the records in queue order. If their
  number differs from the number of records, every record is `Unknown`.
  2xx with an `Id`/`ID` (also `d.Id` in verbose OData) is `Created`; 2xx
  without an ID is `Unknown`; ≥ 400 is `Failed`, with the error text from
  `ResponseJson` or, if that has none, from the `BatchResult` objects in
  order. Anything else is `Unknown`. `Invoke-PnPBatch` throwing makes the
  whole chunk `Unknown`; a queueing error before it makes the chunk `Failed`
  (nothing was sent). With `batchSize` 1, a server error is `Failed`, a
  transport error (I/O, socket, timeout, cancelled, HTTP error without a
  status code) is `Unknown`.
- **JSON:** SharePoint's REST item JSON carries both `Id` and `ID` (whether `ResponseJson` does is left to task 1.1).
  `ConvertFrom-Json` rejects such duplicate keys (case-insensitive), so the
  writer reads it with `System.Text.Json`.
- **Failed-records file (D4):** `failed-records-<yyyyMMdd-HHmmss>[-n].csv` in
  `run.reportDirectory` (default `./reports`), created with `CreateNew`, so
  it never overwrites. Issue codes are joined with `; `, messages with ` | `.
  A source column named like a fixed column gets ` (source)`. The
  `import-reporting` change decides the final naming next to the run report.
- **Unknown is never retried:** the writer sends each record at most once.
