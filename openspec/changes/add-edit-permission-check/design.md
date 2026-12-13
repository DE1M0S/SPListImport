# Design

## Context

`Get-ImportTargetSchema` (`src/SharePoint/SchemaDiscovery.ps1`) resolves the
list with `EffectiveBasePermissions` and calls `Test-ImportAddPermission`
(`src/SharePoint/Connection.ps1`). It runs after connecting and before the
fields are read, so a real import without permission stops before any
further request. The write mode is known at this point: `Assert-ImportWriteMode`
runs before connecting, and `Get-ImportWriteMode` reads it from the options.

## Goals / Non-Goals

**Goals:**

- A real import stops before reading fields or items when the identity lacks
  a permission that its write mode needs.
- `update` does not require a permission it never uses.

**Non-Goals:**

- Item-level permissions (broken inheritance).
- An integration test with a second, restricted identity: the test tenant
  has one app registration. Unit tests mock `EffectiveBasePermissions`.

## Decisions

### D1: Check per write mode, at the schema stage

The check stays where the add check is. One table maps the write mode to the
permissions it needs: `insert` → `AddListItems`; `update` → `EditListItems`;
`upsert` → `AddListItems` and `EditListItems`. Each missing permission is its
own error or warning, in this order: add, then edit. A real import throws on
the first missing permission, so with neither permission an `upsert` reports
`AddPermissionMissing`, as today.

Rejected: checking in the write stage. By then the run has read the
whole list for matching and validated every record, and the user has
confirmed.

### D2: `upsert` needs both, even without planned creates

An `upsert` run where every record matches an item creates nothing. A check
after validation could skip *Add Items* then. That is rejected because the
outcome would depend on the data. The same profile would pass one day and
fail the next. A user who only updates can use `update`.

### D3: Generalize the permission test

`Test-ImportAddPermission` becomes `Test-ImportListPermission -List
-Permission <PermissionKind name>`. The add test keeps its behavior: no
`EffectiveBasePermissions` loaded means "not permitted". The schema gets
`CanEditItems` (`$null` in insert mode, where it is not checked) next to
`CanAddItems`.

### D4: Message and error ID

`SPListImport.EditPermissionMissing`, category `PermissionDenied`:
"The signed-in identity cannot edit items of the list '<list>' on <site>.
The write mode '<mode>' updates existing items. Nothing was written." The
dry-run warning ends with "A real import would stop before writing.", as the
add warning does.

## Risks / Trade-offs

- [`EffectiveBasePermissions` reflects the list, not single items] → Items
  with unique permissions can still fail. Such records end `Failed`, as
  before. This is documented.
- [Behavior change for `update` without *Add Items*] → Intended; no
  productive installation is known.
