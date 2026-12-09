# Proposal

## Why

Large imports fail part-way for transient reasons: throttling, expired
sessions, network drops, a stopped run with `continueOnError = false`.
Today the user's only option is to re-run everything, which creates
duplicates of the items already created, or to hand-pick rows. req-de.md §8
Phase 3 lists "resuming failed imports". Combined with the `Unknown` status
(`import-execution`), this needs rules that never re-create an item that
already exists.

## What Changes

- `Import-SPListData -ResumeFrom <report>` re-runs a previous import from
  its run report. It reads the same source and processes only the records
  that were not created before.
- Records with status `Created` in the previous report are never processed
  again. `Unknown` records are excluded unless the user states on the command
  line that they have checked them (`-IncludeUnknown`).
- The resume refuses to run if the source file changed since the previous
  run (content hash) or if the target site or list differs, because locators
  would no longer identify the same records.
- A resume is a normal run: dry run by default, `-Execute` plus confirmation
  to write, and its own report that references the previous one.
- **Re-import of a failed-records file:** a failed-records CSV written by
  `import-execution`, once corrected by the user, can be imported as an
  ordinary source. Its metadata columns are ignored by mapping. This is the
  path for *data* fixes. `-ResumeFrom` is the path for *transient* failures.
- **Performance optimization** (also §8 Phase 3) is handled as a design-only
  concern: a reproducible local benchmark with mocked SharePoint, recorded in
  the session log, with no spec requirement. SharePoint throughput depends on
  the tenant and on throttling and cannot be reproduced, so a hard
  performance requirement could not be tested honestly.

Out of scope: automatic verification of `Unknown` records against list
content (needs a key concept; see `record-validation` duplicate detection),
resuming with a changed source, merging several reports, scheduling or
automatic retries, parallel writing.

## Capabilities

### New Capabilities

- `import-resume`: re-running a previous import from its report without
  re-creating already created items, covering record selection by previous
  status, source and target consistency checks, the handling of `Unknown`
  records, and re-importing corrected failed-records files.

### Modified Capabilities

None.

## Impact

- Implements req-de.md §8 Phase 3 "Wiederaufnahme fehlgeschlagener Imports"
  (quoted from the original) and addresses "Performance-Optimierung" by
  design. Supports §10.6 (idempotency awareness).
- **Depends on `import-reporting`** for a machine-readable run report that
  holds, at minimum: the source file name and content hash, the source
  options, the target site URL and list, and per record the locator,
  status and item ID. If that report does not hold these, this change is
  blocked.
- Depends on `import-execution` (statuses, failed-records file layout) and
  `import-command` (adds the `-ResumeFrom` and `-IncludeUnknown` parameters).
- Code: `src/Core/Resume.psm1`, parameter additions in `Import-SPListData`,
  Pester tests, a benchmark script under `build/`.
- **Safety guarantees:** none weakened. Resume strengthens §10.6 (no
  re-creation of `Created` records, `Unknown` only on explicit user
  statement), and the dry-run default and confirmation apply unchanged.
