# Proposal

## Why

People, lookup and managed metadata fields cannot be written from the text a
source contains. SharePoint expects user IDs, lookup item IDs and term GUIDs.
req-de.md §5.1 names these as the field types that need "special attention"
and their own resolvers, and FR-06 asks for user existence, lookups and
taxonomy terms to be validated **before** the import starts. Resolution
reads SharePoint, so it needs its own contract next to the pure converters
(`add-value-converters`).

## What Changes

- Resolvers for **User, UserMulti, Lookup, LookupMulti, TaxonomyFieldType,
  TaxonomyFieldTypeMulti**, registered in the converter registry from
  `add-value-converters`, so the engine treats them like converters.
- **Users:** resolved by e-mail address, user principal name or claims login
  name. Display names are rejected because they are ambiguous. SharePoint
  groups resolve by exact name, where the field allows groups. The field's
  selection group restriction is enforced. A user who exists in the directory
  but not yet in the site is valid with a warning, and is added to the site
  only during a real import.
- **Lookups:** resolved by a configurable key field of the lookup list
  (`lookupKeyFields`, defaulting to the lookup field's own display field).
  No match and ambiguous matches are errors.
- **Taxonomy:** resolved by term label (default or other labels), by term path
  (`Parent > Child`), or by term GUID, within the field's term set and anchor.
  Ambiguous labels, deprecated terms and terms not available for tagging are
  errors.
- **Multi-value** variants use the shared multi-value input rules.
- All resolution happens **before any write**, also in the dry run. Results
  (including "not found") are **cached** per import run.
- Resolvers **never create** users, groups, lookup items or terms. The only
  write is the standard SharePoint "ensure user" during a real import.

Out of scope: creating missing terms or lookup items; resolution by display
name; lookups into lists of other site collections (SharePoint does not
support them); lookup values that refer to items created by the same import;
resolving users against external identity sources other than what the site's
people picker sees; Managed Metadata fields bound to a term set in a
site-collection term group of another site.

## Capabilities

### New Capabilities

- `field-resolvers`: resolution of user, lookup and managed-metadata values
  to the identifiers SharePoint stores. It covers identifier formats, scope
  restrictions, ambiguity, caching, and the read-only guarantee.

### Modified Capabilities

None.

## Impact

- Implements req-de.md FR-05 (rows User, UserMulti, Lookup, LookupMulti,
  TaxonomyFieldType, TaxonomyFieldTypeMulti), §5.1 entirely (person/user,
  lookup, taxonomy), the FR-06 checks "user existence", "lookup assignments"
  and "taxonomy terms", and §9 test cases "non-existent users", "non-unique
  lookup values", "multi-selection", "invalid taxonomy terms".
- Code: `src/Converters/` (`UserResolver`, `LookupResolver`,
  `TaxonomyResolver`, `ResolverCache`), `tests/Unit/Converters/` with PnP
  cmdlets mocked, `tests/Integration/` for one real lookup, user and term each.
- Depends on: `add-value-converters` (registry, multi-value rules, issue shape),
  `sharepoint-connection` (an active PnP connection), and `schema-discovery`
  (`LookupList`, `LookupWebId`, `LookupField`, `SelectionMode`,
  `SelectionGroup`, `TermSetId`, `AnchorId`, `SspId`, `AllowMultipleValues`).
- Profile option `lookupKeyFields` (owned by `import-profiles`): a map from
  target field internal name to lookup-list field internal name.
- **Safety guarantees:** insert-only, dry-run default and validation-first are
  unchanged. One documented exception to "only list items are written": during
  a real import (never in a dry run), a resolved user who is not yet a site
  member is added to the site's hidden user information list ("ensure user"),
  as SharePoint itself does when such a user is picked in the UI. Each such
  addition is reported.
