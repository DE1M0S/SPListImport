# Connecting to SharePoint Online

How `Import-SPListData` signs in, what it needs from your tenant, and which
list fields it can write. Normative behavior: the `sharepoint-connection`
and `schema-discovery` specs.

Only **SharePoint Online** is supported, worldwide and in the national
clouds listed under [National clouds](#national-clouds). SharePoint Server
and any other host are rejected before any sign-in. The target must be a
list, not a document library.

## Ways to connect

The importer uses the first of these that applies:

1. **`-Connection`**: a connection object from `Connect-PnPOnline -ReturnConnection`.
2. **The current PnP connection**, if you ran `Connect-PnPOnline` to the
   **same site** beforehand. Nothing is prompted.
3. **A connection the importer opened earlier in this PowerShell session**
   for the same site. Two imports in a row sign in once.
4. **A new sign-in** from parameters:

| Method | Parameters | Use |
|---|---|---|
| Interactive (browser) | `-SiteUrl`, `-ClientId` | an admin at a desktop |
| Device code | `-SiteUrl`, `-ClientId`, `-DeviceLogin` | headless machine, SSH session |
| App-only, certificate in the store | `-SiteUrl`, `-ClientId`, `-Tenant`, `-CertificateThumbprint` | unattended, Windows |
| App-only, certificate file | `-SiteUrl`, `-ClientId`, `-Tenant`, `-CertificatePath` [, `-CertificatePassword`] | unattended, any OS |

```powershell
# Interactive
Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/pmo `
    -List Projects -ClientId 00000000-0000-0000-0000-000000000000

# Reuse your own connection
$connection = Connect-PnPOnline -Url https://contoso.sharepoint.com/sites/pmo -Interactive `
    -ClientId 00000000-0000-0000-0000-000000000000 -ReturnConnection
Import-SPListData -Path ./projects.xlsx -List Projects -Connection $connection

# Unattended, certificate file; the password is a secure string
$password = Read-Host -AsSecureString 'Certificate password'
Import-SPListData -Path ./projects.xlsx -SiteUrl https://contoso.sharepoint.com/sites/pmo -List Projects `
    -ClientId 00000000-0000-0000-0000-000000000000 -Tenant contoso.onmicrosoft.com `
    -CertificatePath ./import-app.pfx -CertificatePassword $password
```

The importer never replaces your current PnP connection. It opens its own
connections with `-ReturnConnection`.

## National clouds

The site URL decides which cloud the importer signs in to. There is no
extra parameter or profile key:

| Site URL | Cloud |
|---|---|
| `https://<tenant>.sharepoint.com/...` | worldwide, including US Government GCC (moderate) |
| `https://<tenant>.sharepoint.us/...` | US Government GCC High |
| `https://<tenant>.sharepoint-mil.us/...` | US Government DoD |
| `https://<tenant>.sharepoint.cn/...` | China (operated by 21Vianet) |

Every sign-in method works the same way in every cloud. When the importer
signs in itself, it passes the matching environment to PnP
(`Connect-PnPOnline -AzureEnvironment USGovernmentHigh`, `USGovernmentDoD`
or `China`). The app registration must be in that cloud's Entra ID; create
it in the cloud's own admin center.

Not supported: the retired Microsoft Cloud Deutschland (`sharepoint.de`)
and the newer sovereign clouds.

> **Not yet verified against a real national-cloud tenant.** Support rests
> on the host names above and PnP's cloud handling, and is covered by unit
> tests only. If sign-in fails in your cloud, connect yourself with
> `Connect-PnPOnline -ReturnConnection` and the right environment, pass the
> connection with `-Connection`, and please report the problem.

## Sign-in settings from a profile

A version 2 import profile can hold the non-secret sign-in settings
(`connection.clientId`, `connection.tenant` and one sign-in method), so a
scheduled job needs only `-ProfilePath`. Details and an example:
[profiles.md](profiles.md#sign-in-settings-version-2).

```powershell
# Unattended with a profile that names client ID, tenant and certificate file
$password = Read-Host -AsSecureString 'Certificate password'   # or from a secret store
Import-SPListData -ProfilePath ./weekly.json -CertificatePassword $password -Execute
```

When both the profile and the command line set something:

| Setting | Result |
|---|---|
| `-ClientId` / `-Tenant` | each replaces the profile's value; the other keeps the profile's |
| `-CertificateThumbprint`, `-CertificatePath` or `-DeviceLogin` | replaces the profile's sign-in method entirely |
| `-Connection` | the profile's `connection` settings are ignored |
| `-CertificatePassword` | command line only; a profile can never hold it |

A relative `connection.certificatePath` is resolved against the profile's
directory.

## The Entra ID app registration

PnP PowerShell no longer has a shared multi-tenant app, so every sign-in
needs **your tenant's own app registration** and its client ID. Without
`-ClientId` (and without an existing connection) the import stops before any
sign-in and says so.

Minimal setup:

1. Microsoft Entra admin center → App registrations → New registration, for
   example "SPListImport". Single tenant.
2. **Interactive and device code:**
   - Authentication → add the platform "Mobile and desktop applications"
     with redirect URI `http://localhost`.
   - For device code, enable "Allow public client flows".
   - API permissions → SharePoint → **Delegated** → `AllSites.Write`, and
     grant admin consent. The import then runs with the signed-in user's own
     list permissions.
3. **App-only (unattended):**
   - Upload the certificate's public key (Certificates & secrets →
     Certificates).
   - API permissions → SharePoint → **Application** → `Sites.Selected`, then
     grant the app `write` on the target site only. A SharePoint admin does
     this, for example with `Grant-PnPEntraIDAppSitePermission`.
   - Client secrets are not supported. SharePoint Online rejects them for
     app-only access.

`Register-PnPEntraIDApp` (PnP PowerShell) can create such a registration in
one step.

## What is never stored

- No passwords, client secrets, certificate passwords or tokens are written
  to profiles, logs, reports or any other file.
- `-PersistLogin` (PnP's on-disk token cache) is never used, so every new
  PowerShell session signs in again.
- `-CertificatePassword` accepts only a secure string, on the command line.
- Import profiles hold at most the non-secret sign-in settings (client ID,
  tenant, certificate thumbprint or file path, device login), and only in
  version 2 (see [profiles.md](profiles.md#sign-in-settings-version-2)).
  `-SaveProfile` writes the same settings, never the password.

## Permissions on the list

Before reading the fields, the importer checks whether the signed-in
identity has the permissions that the
[write mode](import-execution.md#updating-existing-items) needs:

| Write mode | Needs |
|---|---|
| `insert` (default) | *Add Items* |
| `update` | *Edit Items* (not *Add Items*: an update run creates nothing) |
| `upsert` | *Add Items* and *Edit Items*, even if every record matches an item |

SharePoint's *Contribute* permission level has both. For each missing
permission:

- **Dry run:** a warning, and the dry run completes.
- **Real import:** the import stops before reading the fields or any item,
  so nothing is written. With both permissions missing, it reports the add
  permission.

The check uses the permissions on the list. An item with its own
permissions can still reject an update; that record gets the status
`Failed`.

Errors that stop the run:

| ErrorId | Cause |
|---|---|
| `SPListImport.SiteNotSupported` | not a supported SharePoint Online URL ([national clouds](#national-clouds)) |
| `SPListImport.ClientIdRequired` | no client ID (`-ClientId` or profile) and no existing connection |
| `SPListImport.TenantRequired` | certificate sign-in without a tenant (`-Tenant` or profile) |
| `SPListImport.ListNotFound` | no list with that title, URL or ID on the site |
| `SPListImport.ListIsLibrary` | the target is a document library |
| `SPListImport.ListAccessDenied` | the list cannot be read with this connection |
| `SPListImport.AddPermissionMissing` | real import in write mode `insert` or `upsert`, but the identity cannot add items |
| `SPListImport.EditPermissionMissing` | real import in write mode `update` or `upsert`, but the identity cannot edit items |
| `SPListImport.SiteTimeZoneUnknown` / `SiteTimeZoneMismatch` | the site's time zone cannot be mapped (please report it) |

## Which fields are written

The importer reads the list's fields once per run and never changes the list
schema (no new fields, content types, views or settings). A source column
without a matching field is reported as unmapped.

A field is a **writable target** unless the first matching rule excludes it:

1. `read-only`: the field is read-only.
2. `hidden`: the field is hidden.
3. `system-field`: `ID`, `Created`, `Modified`, `Author`, `Editor`, `ContentType`.
4. `computed-type`: type `Computed`, `Calculated`, `Counter`, `File`,
   `Attachments`, `ContentTypeId` or `Guid`.

The lists are in `src/SharePoint/ExcludedFields.psd1`. A writable field whose
type has no converter is **unsupported**: its values cannot be imported, and
the dry run lists it.

Every dry run shows the field overview:

```text
Fields of list 'Projects': 12 total, 7 writable.
  Title [Title] Text, required - writable
  Days Open [DaysOpen] Calculated, optional - excluded: computed-type (Calculated)
  Project Site [Site] Location, optional - writable, unsupported type
  ...
Unsupported writable fields (no converter for the type; values for them cannot be imported): 1
  Project Site [Site] Location
```

## Site time zone

Date and time values without an offset are read as the site's local time.
SharePoint reports the site's time zone only by its own number. The importer
maps that number to a time zone (`src/SharePoint/SiteTimeZones.psd1`). As a
safety check, the mapped zone's UTC offset must match the offset SharePoint
reports.
