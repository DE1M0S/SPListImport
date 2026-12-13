# Spec Delta

## MODIFIED Requirements

### Requirement: Add permission checked before writing
The importer SHALL determine whether the connected identity may add items to the target list when the write mode can create items (`insert` and `upsert`). A dry run SHALL report missing permission as a warning, and a real import SHALL fail before the first write if the permission is missing. In write mode `update` the importer SHALL NOT require the add permission.

#### Scenario: Read-only user, dry run
- **WHEN** a user with read-only access runs a dry run
- **THEN** the dry run completes and warns that the identity cannot add items to the list

#### Scenario: Read-only user, real import
- **WHEN** the same user runs a real import
- **THEN** the import stops before creating any item and reports the missing permission

#### Scenario: Update run without the add permission
- **WHEN** an identity that may edit but not add items runs a real import in write mode `update`
- **THEN** the import is not stopped for the missing add permission

## ADDED Requirements

### Requirement: Edit permission checked before writing
The importer SHALL determine whether the connected identity may edit items of the target list when the write mode can update items (`update` and `upsert`). A dry run SHALL report missing permission as a warning and complete. A real import SHALL fail before the first write with `SPListImport.EditPermissionMissing` if the permission is missing. In write mode `insert` the importer SHALL NOT check the edit permission.

#### Scenario: Add-only user, upsert dry run
- **WHEN** an identity that may add but not edit items runs a dry run in write mode `upsert`
- **THEN** the dry run completes and warns that the identity cannot edit items of the list

#### Scenario: Add-only user, real update import
- **WHEN** the same identity runs a real import in write mode `update` or `upsert`
- **THEN** the import stops with `SPListImport.EditPermissionMissing` before any item is created or changed, and before list items are read for matching

#### Scenario: Insert run without the edit permission
- **WHEN** an identity that may add but not edit items runs a real import in write mode `insert`
- **THEN** the import is not stopped and no edit permission warning is shown
