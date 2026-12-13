# Tasks

## 1. Permission check

- [x] 1.1 Replace `Test-ImportAddPermission` in `src/SharePoint/Connection.ps1` with `Test-ImportListPermission -List -Permission` (D3), and update its callers.
- [x] 1.2 In `Get-ImportTargetSchema`, check the permissions of the write mode (D1): add for `insert`/`upsert`, edit for `update`/`upsert`. A real import throws `SPListImport.EditPermissionMissing` (D4) and a dry run warns. Add `CanEditItems` to the target schema and the context comment in `src/Core/ImportEngine.ps1`.
- [x] 1.3 Unit tests in `tests/Unit/SharePoint/Connection.Tests.ps1`, with the PnP mock helper extended to accept several permissions if needed:
  - an upsert dry run without edit warns and completes;
  - a real update or upsert without edit throws before `Get-PnPField`, `Get-PnPListItem`, `Add-PnPListItem` or `Set-PnPListItem`;
  - an update without add runs;
  - an insert without edit is silent;
  - an upsert without both reports `AddPermissionMissing` first.

## 2. Documentation

- [x] 2.1 Update `docs/sharepoint-connection.md` (permissions on the list: the table of write mode → permissions, the new error ID), `docs/import-execution.md` (the permissions note under "Updating existing items") and README troubleshooting (`SPListImport.EditPermissionMissing`).

## 3. Verification

- [x] 3.1 Run `pwsh ./build/Invoke-Checks.ps1` and verify that all checks pass. Update `TODO.md`: an archive item ordered after `add-sharepoint-connection-and-schema-discovery` and `add-upsert`, and a Done entry.
