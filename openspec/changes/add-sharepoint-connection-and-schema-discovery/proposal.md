# Proposal

## Why

Every import starts by connecting to a SharePoint Online site and reading
the target list's field schema. The schema is what makes SPListImport
schema-driven (req-de.md §1): it decides which fields can be written and how
each value is converted and validated. Mapping, conversion, validation and
writing cannot be specified until it is clear what the importer knows about
the target list and how it got there.

## What Changes

- **Connection** to SharePoint Online through PnP.PowerShell. There are three
  ways in: reuse the session's current PnP connection, pass an existing
  connection object, or connect from parameters with interactive (browser)
  login, device-code login, or an Entra ID app registration with a
  certificate.
- A connection created by the importer is **reused** for later imports to the
  same site in the same PowerShell session.
- **No secrets are persisted**: no passwords, client secrets, certificate
  passwords or tokens in profiles, logs or reports. No persistent token cache
  is enabled.
- Only SharePoint Online URLs (`https://<tenant>.sharepoint.com/...`) are
  accepted. Document libraries are rejected (a V1 non-goal).
- **Schema discovery** reads the target list's fields once per import run and
  builds a field descriptor for each one (identity, type, constraints, lookup,
  user and taxonomy details).
- **Writable target fields** are derived automatically. Read-only, hidden,
  computed and system fields are excluded with a stated reason.
- Writable fields whose type no converter supports are **listed in the dry
  run** (FR-05, last sentence).
- Missing permission to add items is detected before the first write.
- The importer **never changes the list schema**.

Out of scope: SharePoint Server (on-premises), sovereign or national clouds
(GCC High, DoD, China, Germany), managed-identity and client-secret (ACS)
authentication, document libraries, site or list creation, schema changes,
throttling and retry behavior during writes (owned by `import-execution`),
and value conversion itself (owned by `value-conversion`).

## Capabilities

### New Capabilities

- `sharepoint-connection`: establishing, reusing and validating the connection
  to a SharePoint Online site, including the supported authentication methods
  and secret handling.
- `schema-discovery`: reading a target list's field schema into field
  descriptors and deciding which fields are writable, supported or excluded.

### Modified Capabilities

None.

## Impact

- Fully covers req-de.md **FR-02** (SharePoint connection) and **FR-03**
  (schema discovery). Covers the detection half of FR-05's last sentence
  (unknown/unsupported field types are recognized and reported). The §7
  bullets "no automatic list schema changes" and "no passwords or tokens in
  profiles" are covered for the connection and schema side.
- Code: `src/SharePoint/Connection.psm1`, `src/SharePoint/SchemaDiscovery.psm1`
  (req-de.md §4 names `ListReader.psm1`/`FieldResolver.psm1`, and this change
  settles on these two). Unit tests in `tests/Unit/SharePoint/` with PnP
  cmdlets mocked; one opt-in integration test against a test list.
- Command surface: new connection parameters on `Import-SPListData`
  (`-SiteUrl`, `-List`, `-Connection`, `-ClientId`, `-Tenant`,
  `-CertificatePath`, `-CertificateThumbprint`, `-DeviceLogin`). The command
  itself is owned by `import-command`. Profile keys `siteUrl`, `listName`,
  `clientId`, `tenant` and `certificateThumbprint` are non-secret, and their
  schema is owned by `import-profiles`.
- Downstream: `column-mapping` uses the writable/supported classification;
  `value-conversion`, `field-resolvers` and `record-validation` read the field
  descriptor properties defined here.
- Depends on `add-source-adapter-architecture` (format selection fails before
  any connection is made) and on the module skeleton from `import-command`.
- **Safety guarantees:** strengthens them. Schema changes are excluded by
  specification, missing add permission is caught before writing, and
  secrets cannot be persisted. Insert-only and the dry-run default are
  unaffected.
