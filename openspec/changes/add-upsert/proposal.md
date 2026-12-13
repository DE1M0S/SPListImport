# Proposal

## Why

V1 can only create items. Users who keep a list in step with a spreadsheet
that changes over time (status updates, corrected values) have to delete and
re-create items by hand, or end up with duplicates. The insert-only rule was
set as a V1 safety guarantee (req-de.md §7, §10; `import-safety` "Insert
only"). The tool has no known productive installation yet, so the user
decided on 2026-12-13 to rewrite that convention now instead of guarding
around it later. The new rule is "an import writes only what its write mode
allows".

## What Changes

- New option `writeMode` with the values `insert` (default, current
  behavior), `update` and `upsert`. It can be set in the profile (every
  profile version) or with the new `-WriteMode` parameter, which overrides
  the profile.
  - `update` changes existing items only. A record without a matching item
    is an error.
  - `upsert` updates a matching item or creates a new one.
- New option `keyFields`: one or more target field internal names that
  together identify an item (composite key). It is required for `update` and
  `upsert`. It is separate from `duplicateCheckFields`, which keeps warning
  only. Key fields must be mapped and of type Text, Number, Integer or
  single-value Choice.
- Key matching happens during validation, so a dry run shows exactly what
  an executing run would do. New validation errors:
  - `key-value-missing`
  - `key-duplicate-in-source`
  - `key-ambiguous` (more than one item matches)
  - `key-not-found` (`update` mode only)
- Update semantics:
  - Only mapped fields are changed.
  - An empty source cell leaves the existing value unchanged.
  - A matched item whose values already equal the source gets the new status
    `Unchanged` and is not written, so its modified time and version history
    stay untouched.
  - Updates go through `Set-PnPListItem` (the regular update, which keeps
    version history), in the same batches as creates.
- New record statuses `Updated` and `Unchanged` in outcomes, counts, the
  result object, reports and the report JSON Schema (`reportVersion` 2).
- An updates file (CSV) lists every changed field of every `Updated` record
  with its old and new value, as the basis for a manual rollback. It is
  always written when a run updates items, like the failed-records file.
- The confirmation prompt and the dry-run summary show the number of items
  to create and to update.
- **BREAKING (convention, not behavior):** the `import-safety` guarantee
  "Insert only" becomes "Writes limited to the write mode". With the default
  `writeMode` `insert`, behavior is unchanged. The guarantees that remain
  are: never delete items, never change the list schema, dry run by default,
  validation first. AGENTS.md, `openspec/config.yaml` and the docs are
  updated to the new wording.
- `-ResumeFrom` treats `Updated` and `Unchanged` records like `Created`:
  they are never processed again.

Out of scope:

- deleting items, and syncing (removing items that are missing in the
  source);
- matching by SharePoint item ID;
- clearing a field through an empty cell, or any other explicit "clear"
  marker;
- key fields of type DateTime, Lookup, User, managed metadata or
  multi-value;
- optimistic concurrency: an item changed by someone else between
  validation and write is overwritten (last writer wins, documented);
- automatic rollback (the updates file supports a manual one);
- document libraries and attachments (still refused).

## Capabilities

### New Capabilities

- `item-update`: write modes, key fields, matching source records to
  existing items, what an update changes, and the `Unchanged` and
  `Updated` outcomes.

### Modified Capabilities

All capabilities in this list except `import-command` and `import-profiles`
are still delta specs of unarchived changes. This change is archived only
after those changes.

- `import-safety` (from `add-import-safety-guarantees`): "Insert only" is
  renamed and rewritten as "Writes limited to the write mode". The
  confirmation shows create and update counts. The snapshot integration
  test also covers update runs.
- `import-execution` (from `add-dry-run-and-import-execution`): "New items
  only" applies to `insert` mode. A per-record outcome can also be
  `Updated`. Partial batch failure covers updates too.
- `dry-run` (from the same change): the statuses a dry run can assign
  include `Unchanged`. The output shows the planned creates and updates.
- `record-validation` (from `add-record-validation`): an unmapped required
  field does not stop `update`. In `upsert` it makes only the records to be
  created invalid. An empty required cell is allowed for an update. A
  unique value held by the matched item itself is not a conflict.
- `import-reporting` (from `add-import-reporting`): new statuses in the
  counts and record entries, changed field names per updated record, and
  the updates file as a second exception to "No source values by default".
- `import-resume` (from `add-import-resume`): `Updated` and `Unchanged`
  records are never processed again.
- `import-command`: the result object counts `Updated` and `Unchanged`. New
  `-WriteMode` parameter.
- `import-profiles`: the `writeMode` and `keyFields` options.

Historical FR ids: this deviates from req-de.md §7 / §10 (insert only) and
implements the upsert idea listed under "Later" in `TODO.md`.

## Impact

- Safety guarantees:
  - Insert-only is replaced by "writes limited to the write mode". The
    default stays insert.
  - The dry-run default is unchanged.
  - Validation-first is unchanged. Key matching is part of validation.
  - Delete and schema changes are still never done.
- Code:
  - `src/Core/Options.ps1`: the options and their defaults.
  - `src/Core/ImportProfile.ps1` and `schemas/import-profile.schema.json`.
  - `Import-SPListData`: the `-WriteMode` parameter, the confirmation text
    and the result counts.
  - `src/Core/ValidationStage.ps1`: key matching and the rule changes.
  - `src/SharePoint/WriteStage.ps1`: `Set-PnPListItem` in batches, and the
    outcome resolution for updates.
  - `src/Reporting/*`: the statuses, the updates file, and
    `schemas/import-report.schema.json` (`reportVersion` 2).
  - The resume selection.
- Tests: new unit tests with mocked PnP for every new rule, plus an
  integration test that checks that unmatched items stay unchanged and
  matched items change only in their mapped fields.
- Docs: AGENTS.md (safety summary), `openspec/config.yaml` context and
  proposal rule, README, and these files in `docs/`: `safety.md`,
  `import-execution.md`, `profiles.md`, `validation.md`, `reports.md` and
  `resume.md`.
- Dependencies: none new. `Set-PnPListItem -Batch` exists in PnP.PowerShell
  3.5.0 (checked locally).
- Archive order: after `add-import-safety-guarantees`,
  `add-dry-run-and-import-execution`, `add-record-validation`,
  `add-import-reporting` and `add-import-resume`. All of these wait for the
  test tenant.
