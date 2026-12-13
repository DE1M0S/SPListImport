# Proposal

## Why

The write modes `update` and `upsert` (change `add-upsert`) change existing
items, which needs the *Edit Items* permission on the list. Today the importer
checks only *Add Items* before writing. An identity that may add but not edit
items therefore starts an update run, and SharePoint rejects every update:
each record ends `Failed`, after the run has read and validated everything.
The opposite case is also wrong. An identity that may edit but not add items
cannot run `update`, which creates nothing, because the run stops with
`AddPermissionMissing`.

## What Changes

- Schema discovery checks the permissions **the write mode needs**:
  - `insert`: *Add Items*, as today;
  - `update`: *Edit Items* only;
  - `upsert`: both.
- A missing *Edit Items* permission stops a real import before the first
  write, with the new error `SPListImport.EditPermissionMissing`. A dry run
  completes and warns, which is how the add check already behaves.
- `update` no longer needs *Add Items*. Before, such a run stopped with
  `AddPermissionMissing`; now it runs.
- The target schema exposes `CanEditItems` next to `CanAddItems`.
- Docs: `docs/sharepoint-connection.md` (permissions on the list),
  `docs/import-execution.md` (updating existing items), README
  troubleshooting.

Out of scope:

- Checking item-level permissions. Items with broken inheritance can still
  reject an update, and the record is then `Failed`, as today.
- Checking the permissions again during the run.
- A precise check for `upsert` that requires *Add Items* only when
  validation plans at least one create (see design D2).
- Any other permission, such as *Manage Lists*: the tool never changes the
  schema.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `sharepoint-connection`: "Add permission checked before writing" applies
  only to the write modes that create items. New requirement "Edit
  permission checked before writing" for the write modes that update items.
  The capability's delta is still in the active change
  `add-sharepoint-connection-and-schema-discovery`, so this change is
  archived after that one (and after `add-upsert`, which defines the write
  modes).

## Impact

- Code: `src/SharePoint/Connection.ps1` (permission test),
  `src/SharePoint/SchemaDiscovery.ps1` (check per write mode, schema
  property), unit tests in `tests/Unit/SharePoint/Connection.Tests.ps1` and
  the PnP mock helper if it cannot express several permissions.
- Safety guarantees: writes limited to the write mode is unchanged. A run
  without the needed permission stops earlier, before anything is written.
  Dry-run default and validation-first are unchanged.
- Historical requirements: extends the permission check of req-de.md
  FR-02 (SharePoint connection; added by
  `add-sharepoint-connection-and-schema-discovery`) to updates.
- Behavior change: an `update` run by an identity without *Add Items* now
  runs instead of stopping. No productive installation is known (user
  statement, 2026-12-13).
